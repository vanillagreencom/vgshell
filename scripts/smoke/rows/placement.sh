# Show in bar and bar reorder: setPluginPlaced takes a widget off the bar
# and puts it back in its default section and never writes disabledPlugins.
# movePluginWidget moves the same layout entry between section lists and
# positions. The bar's shared widget frame starts a drag only after pointer
# motion and keeps right-click Hide. Over the installed fixture acme.probe,
# a service plus a bar widget that rows/plugins.sh enabled and placed, each
# call is read back from the bar's build records, the user shell.json,
# listPlugins and the service's build record. Pointer checks drag real
# widgets, cancel with Escape, prove a still click stays a click, and prove
# a drag cancels the widget's own click. Outside the bar a drag goes on: a
# drag out and back drops where it returns, a release just inside one bar
# height of the bar drops at the slot nearest along the bar, also with a
# window holding the keyboard, Escape on a drag held far below writes
# nothing, a drag held far below hides the held widget behind its drag
# image (rows/bar.sh reads the image under the pointer), and a release just
# past that line puts the widget back where the drag found it and asks
# there to remove it, with Cancel focused and no focus ring and no drag
# held; Cancel and Escape write nothing, and Remove leaves it unplaced as
# Hide does. After a drop on an empty workspace, and after the question
# closes, the bar holds no keyboard. Controls run a copy whose drag
# capture is missing, a copy whose BarWidget cannot drag, a copy with the
# old cancel of a release outside
# the bar, a copy whose grab leaves the bar's keyboard
# interactivity alone, a copy with neither the focus grab nor that step,
# and a copy whose remove question takes the keyboard's focus reason once
# its window is active. A drag whose neighbours slide slowly must
# still pick the slot before the plugin neighbour, and that copy reading
# the neighbours' drawn boxes picks the slot after it. Over a left zone
# crowded with separators, a drag held at the zone's end reaches the
# section's last slot and drops there, one held at its start reaches the
# slot before the workspaces, and a drag that left the end steps the zone
# no further. Controls run a copy whose hold timer never runs and a copy
# that keeps the end the drag once stood past. When the probe slows the
# zone slide, stock reaches the last slot with the section still moving,
# a copy reading the section's drawn place stays short while it moves,
# and a copy ending its slide on each scroll change settles. Over a right
# zone crowded before its widgets, a drag
# held at its start reaches the section's first slot and drops there, and
# one held at its end reaches the last slot. No tooltip opens while a drag
# is held, and at rest a zone button's tooltip opens on hover. A drag held
# over the centre leaves both zones' room as it was before the drag.
# Controls run a copy whose right zone scrolls as a left zone, and a copy
# whose held drag takes no tooltip share and whose zones follow the
# centre during a drag. A disposable Bar supplies a fixed builtin for
# tests of its frame, membership and ordering beside other widgets. The
# row restores the stock tree and the user file byte for byte. The
# disabled widget the refusals name is acme.tick, disabled for
# them and enabled again.
# loads: scripts/smoke/rows/plugins.sh scripts/smoke/rows/manager.sh scripts/smoke/rows/settings.sh scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: config/shell.json shell/Hosts/BarHost.qml shell/shell.qml -- a startup file the row observes
# loads: scripts/smoke/fixtures/FixtureBar.qml scripts/smoke/fixtures/plugins/fixed-builtin/FixedItem.qml -- copy_fixed_builtin_tree supplies the fixed bar and its member
# loads: shell/Commons/ThemeLogic.js shell/Commons/Tokens.js -- startup files the long-motion check observes through the applied theme
# loads: scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan bin/lib/dbus_wire.py shell/Ui/BarWidget.qml shell/Core/Plugins.qml shell/plugins/vgs.bar/Bar.qml -- loads past the mutation process the row runs
# loads: shell/Core/PluginLogic.js shell/plugins/vgs.settings/Window.qml -- copies edited by the named placement mutations
set -euo pipefail
leak_plugin_setup acme.probe true || { fail "placement: fixture precondition failed"; return 1; }
expect_poll "the shared fixture is built before its dependent reads" True record_exists acme.probe
placement_file="$home/.config/vgshell/shell.json"
placement_saved="$sandbox/shell-before-placement.json"
local placement_entry="$sandbox/shell-placement-entry.json" placement_tree="$sandbox/tree-placement"
local placement_fixed_tree="$sandbox/tree-placement-fixed" placement_fixed_saved="$sandbox/shell-placement-fixed-item.json"
cp -- "$placement_file" "$placement_entry"
copy_fixed_builtin_tree placement-fixed || { fail "placement: fixed builtin tree could not be prepared"; return 1; }
copy_tree placement || { fail "placement: stock tree could not be prepared"; return 1; }
# [enabled, placed] of plugin ID in listPlugins.
placement_listed() { ipc shell listPlugins | py_reply 'import json,sys; r=[p for p in json.load(sys.stdin)["plugins"] if p["id"] == sys.argv[1]]; print(json.dumps([r[0]["enabled"], r[0]["placed"]]) if r else "absent")' "$1"; }
# Whether each bar draws the fixture's widget, as the set of answers over
# every bar: [true] in every bar, [false] in none.
placement_in_bars() { bar_widget_ids | py_reply 'import json,sys; print(json.dumps(sorted(set("acme.probe" in ids for ids in json.load(sys.stdin)))))'; }
placement_service() { ipc shell built | py_reply 'import json,sys; print(any(r["id"] == "acme.probe" and r["kind"] == "service" for r in json.load(sys.stdin).get("service", [])))'; }
# The sections of the user file's layout that hold a fixture entry, one per
# entry, and the user file's disabledPlugins.
placement_sections() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); l=d.get("bar", {}).get("layout", {}); print(json.dumps([s for s in ("left", "center", "right") for e in l.get(s, []) if e["id"] == "acme.probe"]))' "$placement_file"; }
placement_disabled() { python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1])).get("disabledPlugins")))' "$placement_file"; }
# The fixture's `placed` on the manager row the Settings window draws.
placement_page() { ipc smoke readInstance window vgs.settings plugins | py_reply 'import json,sys; print(json.dumps([p["placed"] for p in json.load(sys.stdin) if p["id"] == "acme.probe"][0]))'; }
placement_unchanged() { if cmp -s -- "$placement_file" "$placement_saved"; then echo unchanged; else echo changed; fi; }
placement_same_as() { if cmp -s -- "$placement_file" "$1"; then echo unchanged; else echo changed; fi; }
placement_order() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(json.dumps({s:[e["id"] for e in d["bar"]["layout"][s]] for s in ("left", "center", "right")}))' "$placement_file"; }
placement_visual_order() {
  local key records ids section id box rows=""
  key="$(bar_key)" && records="$(ipc shell built)" || return 1
  ids="$(py_reply 'import json,sys; print(" ".join(r["id"] for r in json.load(sys.stdin)[sys.argv[1]] if r["origin"]=="plugin" or r["kind"]=="bar-widget"))' "$key" <<<"$records")" || return 1
  [[ -n $ids ]] || { echo absent; return; }
  for section in left center right; do
    box="$(ipc smoke barSectionGeometry "$key" "$section")" || return 1
    rows+="$section $box"$'\n'
  done
  for id in $ids; do
    box="$(ipc smoke instanceGeometry "$key" "$id")" || return 1
    rows+="$id $box"$'\n'
  done
  py_reply 'import json,sys
boxes={}
for line in sys.stdin:
    if line.strip():
        ident,value=line.split(" ",1); boxes[ident]=json.loads(value) if value.startswith("[") else None
sections={s:boxes.pop(s) for s in ("left","center","right")}; order={s:[] for s in sections}; errors=[]
for ident,box in boxes.items():
    if box is None or box[2]<=0 or box[3]<=0: errors.append(ident+":not-drawn"); continue
    matches=[s for s,parent in sections.items() if parent is not None and box[0]>=parent[0]-1 and box[1]>=parent[1]-1 and box[0]+box[2]<=parent[0]+parent[2]+1 and box[1]+box[3]<=parent[1]+parent[3]+1]
    if len(matches)!=1: errors.append(ident+":outside-section"); continue
    order[matches[0]].append((box[0],ident))
print(json.dumps({s:[ident for _,ident in sorted(entries)] for s,entries in order.items()}) if not errors else json.dumps({"errors":errors}))' <<<"$rows"
}
placement_center() { ipc smoke instanceGeometry "$(bar_key)" "$1" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print("%d %d" % (x + w / 2, y + h / 2))'; }
# A Row transition can still move a widget after its layout is published.
# Read the same box across the harness's 200 ms polls before pressing it.
placement_point() {
  local box previous="" stable=0
  smoke_poll_tries 200
  for _ in $(seq 1 "$smoke_poll_n"); do
    box="$(ipc smoke instanceGeometry "$(bar_key)" "$1")" || return 1
    [[ $box == \[* ]] || return 1
    if [[ $box == "$previous" ]]; then stable=$((stable + 1)); else stable=0; fi
    if [[ $stable -ge 2 ]]; then
      py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print("%d %d" % (x+w/2,y+h/2))' <<<"$box"
      return
    fi
    previous="$box"
    sleep 0.2
  done
  printf 'placement: widget did not settle: %s\n' "$1" >&2
  return 1
}
# Aim before the neighbour after the gap displaces it, rather than at its
# original midpoint, which can become the slot after the neighbour.
placement_before() {
  local x y source_box gap
  read -r x y < <(placement_point "$1") || return 1
  source_box="$(ipc smoke instanceGeometry "$(bar_key)" "$2")" || return 1
  gap="$(ipc smoke themeValue bar.gap)" || return 1
  py_reply 'import json,sys; width=json.load(sys.stdin)[2]; print("%d %d" % (int(sys.argv[1])-width-float(sys.argv[3]),int(sys.argv[2])))' "$x" "$y" "$gap" <<<"$source_box"
}
placement_drag_widget() {
  local x y
  read -r x y < <(placement_point "$1") || return 1
  hover "$((x + 1))" "$y" && drag "$x" "$y" "$2" "$3"
}
placement_drag_escape() { # ID X Y EXPECTED_SUBMAP [PILL_POINT]
  local id="$1" x2="$2" y2="$3" expected="$4" x y line done_line out_fd in_fd pid status=0
  nested_input_check "$sandbox/click" || return 1
  if [[ -n ${5:-} ]]; then
    read -r x y <<<"$5" || return 1
  else
    read -r x y < <(placement_point "$id") || return 1
  fi
  hover "$((x + 1))" "$y" || return 1
  coproc placement_hold { "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$x2" "$y2" hold; }
  out_fd="${placement_hold[0]}"
  in_fd="${placement_hold[1]}"
  pid="$placement_hold_PID"
  if ! read -r -t 10 line <&"$out_fd"; then
    fail "the held drag reaches the barrier"
    status=1
  elif [[ $line != "holding $x2 $y2" ]]; then
    fail "the held drag barrier reads $line"
    status=1
  fi
  if [[ $status -eq 0 && $expected == vgs:passthrough ]]; then
    expect_poll "a held drag enters the pass-through submap" vgs:passthrough key_submap
  elif [[ $status -eq 0 ]]; then
    expect "a held drag without capture leaves the submap default" default key_submap
  fi
  if [[ $status -eq 0 ]]; then
    type_keys -k Escape || { fail "Escape during the held drag"; status=1; }
  fi
  if [[ $status -eq 0 ]]; then
    expect_poll "Escape during a drag leaves the pass-through submap" default key_submap
    if [[ -n ${5:-} ]]; then
      # The button loses its Qt grab when the core restores the widget.
      # Keep the physical button down for the motion back to that pill.
      expect_poll "Escape cancels the workspace drag" false ipc smoke readInstance "$(bar_key)" "$id" frameDragging
      expect_poll "Escape removes the workspace preview" absent ipc smoke barDragGeometry "$(bar_key)"
      hover "$x" "$y" || status=1
    else
      expect "the press is still held after Escape" true ipc smoke readInstance "$(bar_key)" "$id" frameDragging
    fi
  fi
  printf '\n' >&"$in_fd" || status=1
  exec {in_fd}>&-
  if ! read -r -t 10 done_line <&"$out_fd"; then
    fail "the held drag releases"
    status=1
  fi
  wait "$pid" || status=$?
  exec {out_fd}<&-
  # The held pointer reports its last scripted point, before the hover.
  if [[ -z ${5:-} ]]; then pointer_at="$x2 $y2"; fi
  if [[ $done_line != "dragged $x $y $x2 $y2" ]]; then
    fail "the held drag ended as $done_line"
    status=1
  fi
  return "$status"
}
placement_click_widget() {
  local x y
  read -r x y < <(placement_point "$1") || return 1
  hover "$((x + 1))" "$y" && click "$x" "$y"
}
placement_right_click() {
  local x y
  read -r x y < <(placement_point "$1") || return 1
  hover "$((x + 1))" "$y" && right_click "$x" "$y"
}
# A point half a bar height below the bar, under widget ID's centre.
placement_below() {
  local x y
  read -r x y < <(placement_point "$1") || return 1
  surface_box vgs:bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print("%d %d" % (int(sys.argv[1]), y + h + h / 2))' "$x"
}
placement_bar_left_inside() {
  surface_box vgs:bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print("%d %d" % (x + w / 6, y + h / 2))'
}
# Below the left third of the bar, on either side of the line
# Plugins.dragEnd draws one bar height outside it: 4 px short of it is near
# and drops, 4 px past it is far and asks.
placement_bar_below_left() {
  surface_box vgs:bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print("%d %d" % (x + w / 6, y + h + h - 4))'
}
placement_bar_far_left() {
  surface_box vgs:bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print("%d %d" % (x + w / 6, y + h + h + 4))'
}
# The key capture's begin count, and `released` once a capture begun after
# SINCE has ended: a bar drag's capture ends at its release or cancel, after
# which the drop has written or the cancel has written nothing.
# `left` once the bar's window no longer holds the keyboard, polled as
# expect_poll polls, or `kept` at the bound: the drag's focus grab hands the
# bar the keyboard until the release, or until the remove question takes it.
placement_keyboard_left() {
  local at
  smoke_poll_tries 200 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    at="$(ipc smoke windowFocused "$(bar_key)" acme.probe)" || return 1
    [[ $at == false ]] && { echo left; return; }
    sleep 0.2
  done
  echo kept
}
placement_capture_generation() { ipc smoke keyCaptureState | py_reply 'import json,sys; print(json.load(sys.stdin)[0])'; }
placement_capture_released() { ipc smoke keyCaptureState | py_reply 'import json,sys; g,c=json.load(sys.stdin); print("released" if g > int(sys.argv[1]) and not c else "held")' "$1"; }
# placement_drag_path ID X Y [X Y ...]: a real drag from widget ID's centre
# that first moves inside the bar, so the drag starts there, then passes
# each point and releases at the last.
placement_drag_path() {
  local id="$1" x y
  nested_input_check "$sandbox/click" || return 1
  shift
  read -r x y < <(placement_point "$id") || return 1
  hover "$((x + 1))" "$y" || return 1
  "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$((x - 24))" "$y" "$@" >/dev/null || return 1
  pointer_at="${*: -2:1} ${*: -1}"
}
# The open remove question of the fixture, asked after a drag that found
# the widget at box START: the dialog shows its Remove action, no drag
# holds the widget, and the widget stands at START.
placement_asking() {
  local remove drag box shows=false held=true at=false
  remove="$(ipc smoke popupItemGeometry "$(bar_key)" acme.probe "" "" Button Remove)" || return 1
  drag="$(ipc smoke barDragGeometry "$(bar_key)")" || return 1
  box="$(ipc smoke instanceGeometry "$(bar_key)" acme.probe)" || return 1
  [[ $remove != \[* ]] || shows=true
  [[ $drag != absent ]] || held=false
  [[ $box != "$1" ]] || at=true
  printf '{"remove": %s, "held": %s, "atStart": %s}\n' "$shows" "$held" "$at"
}
# placement_held_far LABEL WANT: a drag of the fixture held far below the
# bar, whose held widget's opacity reads WANT; then its release asks, and
# Escape closes the question.
placement_held_far() {
  local label="$1" want="$2" x y far_x far_y line out_fd in_fd pid
  nested_input_check "$sandbox/click" || return 1
  read -r x y < <(placement_point acme.probe) || return 1
  read -r far_x far_y < <(placement_bar_far_left) || return 1
  hover "$((x + 1))" "$y" || return 1
  coproc placement_far { "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$((x - 24))" "$y" "$far_x" "$far_y" hold; }
  out_fd="${placement_far[0]}" in_fd="${placement_far[1]}" pid="$placement_far_PID"
  read -r -t 10 line <&"$out_fd" || return 1
  [[ $line == "holding $far_x $far_y" ]] || return 1
  geometry expect_poll "$label" "$want" ipc smoke readInstance "$(bar_key)" acme.probe opacity
  printf '\n' >&"$in_fd"
  exec {in_fd}>&-
  read -r -t 10 line <&"$out_fd" || return 1
  wait "$pid" || return 1
  exec {out_fd}<&-
  pointer_at="$far_x $far_y"
  expect_poll "the held far release asks to remove the fixture" true ipc smoke readInstance "$(bar_key)" acme.probe frameDialogOpen
  type_keys -k Escape || return 1
  expect_poll "Escape closes the held far release's question" false ipc smoke readInstance "$(bar_key)" acme.probe frameDialogOpen
}
# placement_far_ask: a drag of the fixture released far below the bar,
# then the remove question it opens.
placement_far_ask() {
  local far_x far_y start
  read -r far_x far_y < <(placement_bar_far_left) || return 1
  placement_point acme.probe >/dev/null || return 1
  start="$(ipc smoke instanceGeometry "$(bar_key)" acme.probe)" || return 1
  placement_drag_path acme.probe "$far_x" "$far_y" || return 1
  expect_poll "a release far below the bar asks to remove the fixture" true ipc smoke readInstance "$(bar_key)" acme.probe frameDialogOpen
  expect_poll "the remove question shows Remove over the widget where the drag found it, with no drag held" '{"remove": true, "held": false, "atStart": true}' placement_asking "$start"
}
# placement_reads LABEL PLACED SECTIONS: the reads after a placement edit.
placement_reads() {
  expect_poll "the bar's build records follow $1" "[$2]" placement_in_bars
  expect_poll "the user file's layout follows $1" "$3" placement_sections
  expect_poll "listPlugins reads the fixture enabled and its placement after $1" "[true, $2]" placement_listed acme.probe
  expect "the fixture's service is still built after $1" True placement_service
  expect "disabledPlugins is unchanged by $1" "$placement_disabled_before" placement_disabled
}

placement_builtin_section() {
  ipc shell listShellConfig | py_reply 'import json,sys; layout=json.load(sys.stdin)["bar"]["layout"]; print(json.dumps([s for s in ("left","center","right") for e in layout[s] if e["id"]==sys.argv[1]]))' "$1"
}
placement_fixed_item_zone() {
  local section="$1" box bounds
  box="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar/fixed-item)" || return
  bounds="$(ipc smoke barSectionGeometry "$(bar_key)" "$section")" || return
  ipc shell listShellConfig | py_reply 'import json,sys; d=json.load(sys.stdin); b=json.loads(sys.argv[2]) if sys.argv[2].startswith("[") else []; s=json.loads(sys.argv[3]) if sys.argv[3].startswith("[") else []; sections=[zone for zone,rows in d.get("bar",{}).get("layout",{}).items() for row in rows if row.get("id")=="vgs.bar/fixed-item"]; inside=len(b)==4 and len(s)==4 and b[2]>0 and b[3]>0 and b[0]>=s[0]-1 and b[0]+b[2]<=s[0]+s[2]+1; print(json.dumps({"sections":sections,"inside":inside}))' "$section" "$box" "$bounds"
}
placement_zone_point() {
  surface_box vgs:bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); zone={"left":1,"center":3,"right":5}.get(sys.argv[1]); print("%d %d"%(x+w*zone/6,y+h/2) if zone else "unknown")' "$1"
}
placement_fixed_item_hidden() {
  local records before
  records="$(ipc shell built)" || return
  before="$(cat "$placement_fixed_saved")" || return
  ipc shell listShellConfig | py_reply 'import json,sys; effective=json.load(sys.stdin); records=json.loads(sys.argv[1]); before=json.loads(sys.argv[2]); user=json.load(open(sys.argv[3])); bars=[rows for host,rows in records.items() if host.startswith("bar:")]; layout=effective.get("bar",{}).get("layout",{}); placed=any(row.get("id")=="vgs.bar/fixed-item" for rows in layout.values() for row in rows); built=any(row.get("id")=="vgs.bar/fixed-item" for rows in bars for row in rows); unchanged=all(user.get(key)==before.get(key) for key in ("plugins","disabledPlugins")); print(json.dumps({"placed":placed,"built":built,"ownerEnabled":"vgs.bar" not in effective.get("disabledPlugins",[]),"settingsKept":unchanged}) if bars else "absent")' "$records" "$before" "$placement_file"
}
placement_fixed_item_hide_menu() {
  local id="${1:-vgs.bar/fixed-item}"
  placement_right_click "$id" || return 1
  expect_poll "builtin right click opens the shared menu" true ipc smoke readInstance "$(bar_key)" "$id" frameMenuOpen
  expect "builtin Hide keeps the owner's independent enablement" '[true, false]' placement_fixed_item_hide_facts "$id"
  type_keys -k Down -k Return || return 1
}
placement_fixed_item_hide_facts() {
  ipc smoke barWidgetFrameFacts "$(bar_key)" "${1:-vgs.bar/fixed-item}" | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d.get("builtin"),d.get("stops")]))'
}
placement_builtin_field() {
  ipc smoke invokeInstance window vgs.settings fieldBoolean "{\"id\":\"$1\",\"key\":\"\"}"
}
placement_builtin_toggle() {
  expect "the existing builtin switch takes keyboard focus" focused ipc smoke invokeInstance window vgs.settings focusBoolean "{\"id\":\"$1\",\"key\":\"\"}"
  type_keys -k Space
}
placement_builtin_saved() {
  python3 - "$placement_file" "$sandbox/shell-before-builtin-field.json" "$1" <<'PY'
import json,sys
after,before=[json.load(open(path)) for path in sys.argv[1:3]]; ident=sys.argv[3]
def without_entry(d):
    for rows in d.get("bar",{}).get("layout",{}).values(): rows[:]=[e for e in rows if e.get("id")!=ident]
    return d
sections=[section for section,rows in after.get("bar",{}).get("layout",{}).items() for row in rows if row.get("id")==ident]
print(json.dumps({"sections":sections,"otherStateKept":without_entry(after)==without_entry(before)}))
PY
}
placement_before_fixed_item() {
  local item tick bounds
  item="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar/fixed-item)" || return
  tick="$(ipc smoke instanceGeometry "$(bar_key)" acme.tick)" || return
  bounds="$(ipc smoke barSectionGeometry "$(bar_key)" center)" || return
  ipc shell listShellConfig | py_reply 'import json,sys; d=json.load(sys.stdin); item,tick,bounds=[json.loads(a) if a.startswith("[") else [] for a in sys.argv[1:]]; center=[r["id"] for r in d.get("bar",{}).get("layout",{}).get("center",[]) if r.get("id") in ("vgs.bar/fixed-item","acme.tick")]; visual=all(len(b)==4 and b[2]>0 for b in (item,tick,bounds)) and tick[0]+tick[2]<=item[0]+1 and tick[0]>=bounds[0]-1 and item[0]+item[2]<=bounds[0]+bounds[2]+1; print(json.dumps({"center":center,"before":visual}))' "$item" "$tick" "$bounds"
}

# A test-owned bar exercises the core's fixed catalogue and widget frame.
stop_shell || return 1
user_config_write fixed_builtin_layout "$placement_file" || { fail "placement: fixed builtin profile could not be written"; return 1; }
start_shell "$placement_fixed_tree" "$sandbox/placement-fixed-item.log" || return 1
expect_builtins "the disposable bar registers the fixed item" '["vgs.bar/fixed-item"]'
geometry read_bar_settled "the fixed-item bar maps and reserves its top space"

# Each fixed item interaction uses the complete settled profile as its restore point.
expect "the fixed item starts its interaction checks in center" ok ipc shell movePluginWidget vgs.bar/fixed-item center 0
cp -- "$placement_file" "$placement_fixed_saved"
expect "the fixed item move snapshot includes its wrapper" '["acme.probe","acme.tick","vgs.bar/fixed-item","vgs.workspaces"]' ipc smoke rememberBarWidgets "$(bar_key)"
for item_zone in left center right; do
  read -r item_x item_y < <(placement_zone_point "$item_zone") || fail "the fixed item zone target is unreadable"
  placement_drag_widget vgs.bar/fixed-item "$item_x" "$item_y" || fail "the fixed item pointer move completes"
  geometry expect_poll "fixed item pointer drop keeps the ordinary entry inside $item_zone" "{\"sections\": [\"$item_zone\"], \"inside\": true}" placement_fixed_item_zone "$item_zone"
  expect "fixed item transfer keeps every original wrapper" '[]' ipc smoke barWidgetIdentities
  expect_poll "fixed item transfer releases keyboard capture" default key_submap
done
expect "the fixed item move snapshot is released" ok ipc smoke forgetBarWidgets
user_config_restore "$placement_fixed_saved" || return 1
expect_poll "the settled fixed item profile returns" '["center"]' placement_builtin_section vgs.bar/fixed-item
expect "the neighbor moves away before its drop to the fixed item's left" ok ipc shell movePluginWidget acme.tick right 0
expect "the fixed item is in the neighbor drag snapshot" '["acme.probe","acme.tick","vgs.bar/fixed-item","vgs.workspaces"]' ipc smoke rememberBarWidgets "$(bar_key)"
read -r item_x item_y < <(placement_before vgs.bar/fixed-item acme.tick) || fail "the point before the fixed item is unreadable"
placement_drag_widget acme.tick "$item_x" "$item_y" || fail "the neighbor pointer drop completes"
geometry expect_poll "a widget pointer drop reaches the fixed item's left in center" '{"center": ["acme.tick", "vgs.bar/fixed-item"], "before": true}' placement_before_fixed_item
expect_poll "the neighbor drop releases keyboard capture" default key_submap
expect "dropping beside the fixed item keeps its wrapper and every other widget" '[]' ipc smoke barWidgetIdentities
expect "the neighbor drag snapshot is released" ok ipc smoke forgetBarWidgets
user_config_restore "$placement_fixed_saved" || return 1
expect_poll "the fixed item profile returns before Hide" '["center"]' placement_builtin_section vgs.bar/fixed-item
placement_fixed_item_hide_menu || fail "the fixed item shared Hide action completes"
expect_poll "fixed item Hide removes only its ordinary placement" '{"placed": false, "built": false, "ownerEnabled": true, "settingsKept": true}' placement_fixed_item_hidden
expect_poll "fixed item Hide releases keyboard capture" default key_submap
expect "Settings opens the bar's placement fields after fixed item Hide" ok ipc shell summon window vgs.settings '{"plugin":"vgs.bar"}'
expect_poll "the hidden fixed item retains its existing boolean field" '{"type":"boolean","value":false,"checked":false,"enabled":true}' placement_builtin_field vgs.bar/fixed-item
cp -- "$placement_fixed_saved" "$sandbox/shell-before-builtin-field.json"
placement_builtin_toggle vgs.bar/fixed-item || fail "the fixed item recovery switch executes"
expect_poll "the fixed item switch restores the sole layout state" '{"sections": ["center"], "otherStateKept": true}' placement_builtin_saved vgs.bar/fixed-item
expect_poll "the restored fixed item field reads its ordinary membership" '{"type":"boolean","value":true,"checked":true,"enabled":true}' placement_builtin_field vgs.bar/fixed-item
expect_poll "the restored fixed item has no Hide confirmation" false ipc smoke readInstance "$(bar_key)" vgs.bar/fixed-item frameDialogOpen
cp -- "$placement_file" "$sandbox/shell-before-builtin-field.json"
placement_builtin_toggle vgs.bar/fixed-item || fail "the fixed item Hide switch executes"
expect_poll "the fixed item switch hides without second state" '{"sections": [], "otherStateKept": true}' placement_builtin_saved vgs.bar/fixed-item
expect_poll "the fixed item field remains available when its wrapper is absent" '{"type":"boolean","value":false,"checked":false,"enabled":true}' placement_builtin_field vgs.bar/fixed-item
placement_builtin_toggle vgs.bar/fixed-item || fail "the fixed item switch restores again"
expect_poll "the fixed item switch recovers again" '{"sections": ["center"], "otherStateKept": true}' placement_builtin_saved vgs.bar/fixed-item
expect "Settings closes after builtin recovery" ok ipc shell hide window vgs.settings
user_config_restore "$placement_fixed_saved" || return 1
expect_builtins "restoring the settled profile registers the fixed item" '["vgs.bar/fixed-item"]'
placement_bar_cleanups() {
  ipc shell built | py_reply 'import json,sys; bars=[rows for host,rows in json.load(sys.stdin).items() if host.startswith("bar:")]; counts=[r["pendingCleanups"] for rows in bars for r in rows if r["id"]=="vgs.bar" and r["origin"]=="core"]; print(json.dumps(sorted(counts)) if len(counts)==len(bars) and bars else "absent")'
}
placement_cleanup_baseline="$(placement_bar_cleanups)" || fail "the bar registration count is unreadable"
for builtin_round in 1 2; do
  for builtin_id in vgs.bar/fixed-item; do
    expect "an ordinary builtin can leave its owner bar" ok ipc shell setPluginPlaced "$builtin_id" false
    expect_poll "builtin removal leaves no ordinary placement" '[]' placement_builtin_section "$builtin_id"
    user_config_restore "$placement_fixed_saved" || return 1
    expect_builtins "the whole settled profile restores one registration per builtin" '["vgs.bar/fixed-item"]'
    expect_poll "builtin restore balances its owner's registration releases" "$placement_cleanup_baseline" placement_bar_cleanups
  done
  expect "the owner bar can be disabled after builtin removal cycles" 'ok hidden=acme.probe,acme.tick,vgs.workspaces' ipc shell setPluginEnabled vgs.bar false
  expect_builtins "bar teardown releases every builtin registration" '[]'
  expect_poll "bar teardown releases keyboard capture" default key_submap
  expect "the owner bar can return after teardown" ok ipc shell setPluginEnabled vgs.bar true
  expect_builtins "bar re-enable registers each builtin once" '["vgs.bar/fixed-item"]'
  expect_poll "the new owner has the same pending registrations" "$placement_cleanup_baseline" placement_bar_cleanups
done

if copy_tree placement-fixed-item-zone-control "$placement_fixed_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-fixed-item-zone-control "$sandbox"; then
  stop_shell || return 1
  user_config_restore "$placement_fixed_saved" || return 1
  start_shell "$sandbox/tree-placement-fixed-item-zone-control" "$sandbox/placement-fixed-item-zone-control.log" || return 1
  read -r item_x item_y < <(placement_zone_point left) || fail "control: the left fixed item target is unreadable"
  placement_drag_widget vgs.bar/fixed-item "$item_x" "$item_y" || fail "control: the fixed item pointer reaches the left zone"
  expect_poll "control: a forced center target makes the fixed item zone reader reject left" '{"sections": ["center"], "inside": false}' placement_fixed_item_zone left
  expect_poll "control: fixed item zone capture is released" default key_submap
else
  fail "the fixed item zone control could not prepare its copy"
fi

if copy_tree placement-fixed-item-before-control "$placement_fixed_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-fixed-item-before-control "$sandbox"; then
  stop_shell || return 1
  user_config_restore "$placement_fixed_saved" || return 1
  start_shell "$sandbox/tree-placement-fixed-item-before-control" "$sandbox/placement-fixed-item-before-control.log" || return 1
  expect "control: the neighbor starts away from center" ok ipc shell movePluginWidget acme.tick right 0
  read -r item_x item_y < <(placement_before vgs.bar/fixed-item acme.tick) || fail "control: the point before the fixed item is unreadable"
  placement_drag_widget acme.tick "$item_x" "$item_y" || fail "control: the neighbor pointer reaches the fixed item's left"
  geometry expect_poll "control: an ignored neighbor makes the same center-before reader reject the drop" '{"center": ["vgs.bar/fixed-item", "acme.tick"], "before": false}' placement_before_fixed_item
  expect_poll "control: fixed item neighbor capture is released" default key_submap
else
  fail "the fixed item neighbor control could not prepare its copy"
fi

if copy_tree placement-fixed-item-hide-control "$placement_fixed_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-fixed-item-hide-control "$sandbox"; then
  stop_shell || return 1
  user_config_restore "$placement_fixed_saved" || return 1
  start_shell "$sandbox/tree-placement-fixed-item-hide-control" "$sandbox/placement-fixed-item-hide-control.log" || return 1
  placement_fixed_item_hide_menu || fail "control: the real fixed item menu executes"
  expect_poll "control: an inert shared Hide callback makes the same removal reader reject it" '{"placed": true, "built": true, "ownerEnabled": true, "settingsKept": true}' placement_fixed_item_hidden
  expect_poll "control: fixed item Hide capture is released" default key_submap
else
  fail "the fixed item Hide control could not prepare its copy"
fi

# Each control invokes the drawn field's keyboard path, not a manager substitute.
if copy_tree placement-builtin-field-control "$placement_fixed_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-builtin-field-control "$sandbox"; then
  stop_shell || return 1
  user_config_restore "$placement_fixed_saved" || return 1
  start_shell "$sandbox/tree-placement-builtin-field-control" "$sandbox/placement-builtin-field-control.log" || return 1
  expect "control: the fixed item leaves its ordinary entry" ok ipc shell setPluginPlaced vgs.bar/fixed-item false
  cp -- "$placement_file" "$sandbox/shell-before-builtin-field.json"
  expect "control: Settings opens the hidden builtin field" ok ipc shell summon window vgs.settings '{"plugin":"vgs.bar"}'
  expect_poll "control: the hidden fixed item switch remains available" '{"type":"boolean","value":false,"checked":false,"enabled":true}' placement_builtin_field vgs.bar/fixed-item
  placement_builtin_toggle vgs.bar/fixed-item || fail "control: the real field receives Space"
  expect_poll "control: an inert field callback makes the restore reader reject it" '{"sections": [], "otherStateKept": true}' placement_builtin_saved vgs.bar/fixed-item
  expect "control: a refused restore keeps the checked value bound" '{"type":"boolean","value":false,"checked":false,"enabled":true}' placement_builtin_field vgs.bar/fixed-item
else
  fail "the builtin field control could not prepare its copy"
fi
if copy_tree placement-builtin-catalogue-control "$placement_fixed_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-builtin-catalogue-control "$sandbox"; then
  stop_shell || return 1
  user_config_restore "$placement_fixed_saved" || return 1
  start_shell "$sandbox/tree-placement-builtin-catalogue-control" "$sandbox/placement-builtin-catalogue-control.log" || return 1
  expect "control: the fixed item leaves its ordinary entry" ok ipc shell setPluginPlaced vgs.bar/fixed-item false
  expect "control: Settings opens the catalogue with the hidden fixed item" ok ipc shell summon window vgs.settings '{"plugin":"vgs.bar"}'
  expect_poll "control: placement-dependent discovery loses the hidden fixed item field" absent placement_builtin_field vgs.bar/fixed-item
else
  fail "the builtin catalogue control could not prepare its copy"
fi
if copy_tree placement-builtin-confirm-control "$placement_fixed_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-builtin-confirm-control "$sandbox"; then
  stop_shell || return 1
  user_config_restore "$placement_fixed_saved" || return 1
  start_shell "$sandbox/tree-placement-builtin-confirm-control" "$sandbox/placement-builtin-confirm-control.log" || return 1
  placement_fixed_item_hide_menu || fail "control: the actual Hide menu executes"
  expect_poll "control: a confirmation leaves the fixed item placed" '{"placed": true, "built": true, "ownerEnabled": true, "settingsKept": true}' placement_fixed_item_hidden
  expect_poll "control: the confirmation reader rejects direct Hide" true ipc smoke readInstance "$(bar_key)" vgs.bar/fixed-item frameDialogOpen
  type_keys -k Escape
  expect_poll "control: Escape releases confirmation capture" default key_submap
else
  fail "the builtin confirmation control could not prepare its copy"
fi

# Run the plugin widget drags, zone scrolling and spacer checks on stock Bar.
stop_shell || return 1
user_config_restore "$placement_entry" || { fail "placement: the stock profile could not be restored"; return 1; }
start_shell "$placement_tree" "$sandbox/placement-stock.log" || return 1
expect_poll "the fixture starts enabled and placed" '[true, true]' placement_listed acme.probe
expect_poll "the fixture is drawn after the stock tree starts" '[true]' placement_in_bars
placement_disabled_before="$(placement_disabled)" || fail "the user file's disabledPlugins is unreadable"
expect "Clock starts the stock drag checks in center" ok ipc shell movePluginWidget vgs.clock center 0
cp -- "$placement_file" "$placement_saved"
# The operations change these four entries. Every other saved entry,
# including disabled widgets, must retain its section and relative order.
placement_expected_order() {
  py_reply 'import json,sys
baseline=json.load(sys.stdin)["bar"]["layout"]; want=json.loads(sys.argv[1])
owned={"acme.tick","acme.probe","vgs.clock","vgs.workspaces"}
print(json.dumps({s:want[s]+[e["id"] for e in baseline[s] if e["id"] not in owned] for s in want}))' "$1" <"$placement_saved"
}
placement_drawn_start='{"left": ["vgs.workspaces"], "center": ["acme.probe", "vgs.clock", "acme.tick"], "right": []}'
placement_drawn_before='{"left": ["vgs.workspaces"], "center": ["vgs.clock", "acme.probe", "acme.tick"], "right": []}'
placement_drawn_after='{"left": ["vgs.workspaces"], "center": ["vgs.clock", "acme.tick", "acme.probe"], "right": []}'
placement_drawn_left='{"left": ["acme.probe", "vgs.workspaces"], "center": ["vgs.clock", "acme.tick"], "right": []}'
placement_drawn_pointer_left='{"left": ["vgs.workspaces", "acme.probe"], "center": ["vgs.clock", "acme.tick"], "right": []}'
placement_drawn_right='{"left": ["vgs.workspaces"], "center": ["vgs.clock", "acme.tick"], "right": ["acme.probe"]}'
for placement_expected in start before after left pointer_left right; do
  placement_drawn_name="placement_drawn_$placement_expected"
  placement_full="$(placement_expected_order "${!placement_drawn_name}")" || fail "the complete placement expectation is unreadable"
  printf -v "placement_want_$placement_expected" '%s' "$placement_full"
done

# These stock families exercise the production model across a section move
# and a reorder without a fixed catalogue.
placement_spacer_layout() {
  python3 - "$placement_file" <<'PY'
import json, sys

with open(sys.argv[1]) as source:
    config = json.load(source)
layout = config["bar"]["layout"]
layout["left"].append({"id": "vgs.bar/gap-1"})
layout["center"].insert(0, {"id": "vgs.bar/separator-1"})
print(json.dumps(config))
PY
}
placement_left_builtin_order() {
  local key gap separator left
  key="$(bar_key)" && gap="$(ipc smoke instanceGeometry "$key" vgs.bar/gap-1)" \
    && separator="$(ipc smoke instanceGeometry "$key" vgs.bar/separator-1)" \
    && left="$(ipc smoke barSectionGeometry "$key" left)" || return 1
  [[ $gap == \[* && $separator == \[* && $left == \[* ]] || { echo absent; return; }
  py_reply 'import json,sys
gap=json.load(sys.stdin); separator,left=map(json.loads,sys.argv[1:])
print(left[0]-1 <= gap[0] < separator[0] <= left[0]+left[2]-separator[2]+1)' "$separator" "$left" <<<"$gap"
}
placement_reorder_spacers() { # PREFIX IDENTITY_LABEL REPLACED_IDS
  local prefix="$1"
  user_config_write placement_spacer_layout || { fail "${prefix}the spacers could not be placed"; return 1; }
  expect_builtins "${prefix}the gap and separator register in their original sections" '["vgs.bar/gap-1","vgs.bar/separator-1"]'
  expect_poll "${prefix}the separator starts in center" '["center"]' placement_builtin_section vgs.bar/separator-1
  expect "${prefix}the snapshot includes both builtins and the widgets" '["acme.probe","acme.tick","vgs.bar/gap-1","vgs.bar/separator-1","vgs.clock","vgs.workspaces"]' ipc smoke rememberBarWidgets "$(bar_key)"
  expect "${prefix}the separator moves beside workspaces through the ordinary API" ok ipc shell movePluginWidget vgs.bar/separator-1 left 0
  expect_builtins "${prefix}both builtins keep their IDs after the section move" '["vgs.bar/gap-1","vgs.bar/separator-1"]'
  expect_poll "${prefix}the separator reaches the left section" '["left"]' placement_builtin_section vgs.bar/separator-1
  expect "${prefix}the gap moves before the separator through the ordinary API" ok ipc shell movePluginWidget vgs.bar/gap-1 left 0
  geometry expect_poll "${prefix}the ordinary API reorders the existing builtins" True placement_left_builtin_order
  expect "$2" "$3" ipc smoke barWidgetIdentities
  expect "${prefix}the builtin snapshot is released" ok ipc smoke forgetBarWidgets
}
placement_reorder_spacers "" "builtin section transfer and reorder keep all objects" '[]' || return 1
expect "the separator returns to center after its ordinary reorder" ok ipc shell movePluginWidget vgs.bar/separator-1 center 0
expect "the gap leaves the bar through the ordinary API" ok ipc shell setPluginPlaced vgs.bar/gap-1 false
expect_builtins "the gap's registration is released" '["vgs.bar/separator-1"]'
expect "the separator leaves the bar through the ordinary API" ok ipc shell setPluginPlaced vgs.bar/separator-1 false
expect_builtins "the separator's registration is released" '[]'
expect_poll "the ordinary reorder restores the complete saved profile" "$placement_want_right" placement_order

# Read the two sides of the slot decision before sending the pointer motion.
placement_workspaces_split() { # POINTER_X SPACING
  local key drag center clock tick
  key="$(bar_key)" && drag="$(ipc smoke barDragGeometry "$key")" \
    && center="$(ipc smoke barSectionGeometry "$key" center)" \
    && clock="$(ipc smoke instanceGeometry "$key" vgs.clock)" \
    && tick="$(ipc smoke instanceGeometry "$key" acme.tick)" || return 1
  [[ $drag == \{* && $center == \[* && $clock == \[* && $tick == \[* ]] || { echo absent; return; }
  py_reply 'import json,sys
pointer, spacing=map(float,sys.argv[1:3]); drag,center,clock,tick=map(json.loads,sys.argv[3:])
if (drag["section"],drag["index"]) != ("center",0):
    print("preview-moved"); sys.exit()
# The gap stands first, then Clock and the tick. Their widths
# and the section origin give the two settled midpoints.
clock_x=center[0]+drag["gap"][2]+spacing
settled=clock_x+clock[2]+spacing+tick[2]/2
left=max(clock[0]+clock[2]/2,clock_x+clock[2]/2,tick[0]+tick[2]/2)
print("split" if left+1<=pointer<=settled-1 else "left=%g pointer=%g settled=%g" % (left,pointer,settled))' \
    "$1" "$2" "$drag" "$center" "$clock" "$tick" <<<'{}'
}
# Hold the workspaces widget's shared frame across a section move into a
# plugin neighbour. The same pointer barrier proves it stays the grabbed object.
# PATH `stepped` holds the drag just inside the centre third until the
# preview stands there, then sends the one motion to the target, so that
# motion reads neighbours the gap has displaced, whatever the shell's pace.
# WANT is the slot the preview must name under the name SLOT; LABEL starts
# every other check's name.
placement_held_workspaces() { # PATH WANT SLOT LABEL
  local path="$1" want="$2" slot="$3" label="$4" x y tx ty px source_box gap barrier out_fd in_fd hold_pid
  nested_input_check "$sandbox/click" || return 1
  read -r x y < <(placement_point vgs.workspaces) || return 1
  # The gap widens the centred section by the dragged width and spacing,
  # so the tick settles half that distance right of its original box.
  # Aim one pixel before that settled edge: before Clock or before
  # the tick, the gap leaves this point between their settled middles.
  read -r tx ty < <(placement_point acme.tick) || return 1
  source_box="$(ipc smoke instanceGeometry "$(bar_key)" vgs.workspaces)" || return 1
  gap="$(ipc smoke themeValue bar.gap)" || return 1
  tx="$(ipc smoke instanceGeometry "$(bar_key)" acme.tick | py_reply 'import json,sys; tick=json.load(sys.stdin); source=json.loads(sys.argv[1]); print(int(tick[0]+(source[2]+float(sys.argv[2]))/2)-1)' "$source_box" "$gap")" || return 1
  px="$tx"
  if [[ $path == stepped ]]; then
    px="$(surface_box vgs:bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/3)+2)')" || return 1
  fi
  expect "${label}the workspaces drag snapshot includes all widgets" '["acme.probe","acme.tick","vgs.clock","vgs.workspaces"]' ipc smoke rememberBarWidgets "$(bar_key)"
  hover "$((x + 1))" "$y" || return 1
  coproc builtin_hold { "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$px" "$ty" hold; }
  out_fd="${builtin_hold[0]}" in_fd="${builtin_hold[1]}" hold_pid="$builtin_hold_PID"
  read -r -t 10 barrier <&"$out_fd" || return 1
  [[ $barrier == "holding $px $ty" ]] || return 1
  if [[ $path == stepped ]]; then
    expect_poll "${label}the workspaces preview enters the centre before Clock" '["center", 0]' placement_preview_slot
    geometry expect "${label}the next pointer position separates the tick's drawn and settled midpoints" split placement_workspaces_split "$tx" "$gap"
    hover "$tx" "$ty" || return 1
  fi
  expect_poll "${label}the workspaces drag holds keyboard capture" vgs:passthrough key_submap
  expect "${label}the workspaces widget's press stays held across visual section transfer" true ipc smoke readInstance "$(bar_key)" vgs.workspaces frameDragging
  expect "${label}the held workspaces preview keeps every widget object" '[]' ipc smoke barWidgetIdentities
  # The last motion publishes the slot, and no later one changes it.
  expect_poll "$slot" "$want" placement_preview_slot
  printf '\n' >&"$in_fd"
  exec {in_fd}>&-
  read -r -t 10 barrier <&"$out_fd" || return 1
  wait "$hold_pid" || return 1
  exec {out_fd}<&-
  pointer_at="$tx $ty"
  expect_poll "${label}the workspaces pointer drop persists its new section" '["center"]' placement_builtin_section vgs.workspaces
  expect "${label}the workspaces pointer drop keeps every object" '[]' ipc smoke barWidgetIdentities
  expect_poll "${label}the workspaces drop releases keyboard capture" default key_submap
  expect "${label}the workspaces drag snapshot is released" ok ipc smoke forgetBarWidgets
}
placement_preview_slot() { ipc smoke barDragGeometry "$(bar_key)" | py_reply 'import json,sys; state=json.load(sys.stdin); print(json.dumps([state["section"],state["index"]]) if isinstance(state,dict) else "absent")'; }
placement_held_workspaces paced '["center", 1]' "the workspaces preview selects before its plugin neighbour" "" || fail "the workspaces held pointer move completes"
expect "workspaces returns to left after its pointer move" ok ipc shell movePluginWidget vgs.workspaces left 0
cp -- "$placement_file" "$sandbox/shell-before-workspaces-escape.json"
read -r tick_x tick_y < <(placement_point acme.tick) || fail "the workspaces Escape target is unreadable"
placement_focused_workspace() { hypr -j activeworkspace | py_reply 'import json,sys; print(json.load(sys.stdin)["id"])'; }
workspace_before="$(placement_focused_workspace)" || fail "the focused workspace is unreadable"
workspace_target=1
[[ $workspace_before == 1 ]] && workspace_target=2
workspace_box="$(ipc smoke itemGeometry "$(bar_key)" vgs.workspaces BarItem "$workspace_target")" || fail "the workspace pill is unreadable"
workspace_point="$(py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print("%d %d" % (x+w/2,y+h/2))' <<<"$workspace_box")" || fail "the workspace pill point is unreadable"
read -r workspace_x workspace_y <<<"$workspace_point"
read_count workspace_capture "the capture count before the workspace drag" placement_capture_generation
placement_drag_escape vgs.workspaces "$tick_x" "$tick_y" vgs:passthrough "$workspace_point" || fail "the workspaces Escape press completes"
expect "workspaces Escape leaves its layout unchanged" unchanged placement_same_as "$sandbox/shell-before-workspaces-escape.json"
expect_poll "workspaces Escape leaves no keyboard capture" default key_submap
expect "the return starts no second drag" "$((workspace_capture + 1))" placement_capture_generation
expect "releasing on the canceled pill leaves the workspace alone" "$workspace_before" placement_focused_workspace
read_count workspace_presses "workspace presses before the fresh click" log_lines 'bar: press plugin=vgs\.workspaces$'
hover "$((workspace_x + 1))" "$workspace_y" && click "$workspace_x" "$workspace_y" || fail "the still workspace click completes"
expect_poll "a still click on a workspace pill keeps its workspace action" "$workspace_target" placement_focused_workspace
expect "the fresh click adds exactly one workspace press" "$((workspace_presses + 1))" log_lines 'bar: press plugin=vgs\.workspaces$'
expect "the original workspace returns after the pill click" ok probe dispatch "focusWorkspace $workspace_before"
expect_poll "the original workspace is focused again" "$workspace_before" placement_focused_workspace

expect "disabling acme.tick for the refusals is allowed" ok ipc shell setPluginEnabled acme.tick false
expect_poll "acme.tick reads disabled for the refusals" False plugin_enabled acme.tick
placement_refused="$sandbox/shell-before-placement-refusals.json"
cp -- "$placement_file" "$placement_refused"
expect "an id no plugin has is unknown" "unknown: acme.nowhere" ipc shell setPluginPlaced acme.nowhere true
expect "a plugin without a bar widget is refused" "refused: placed=acme.bare reason=no-bar-widget" ipc shell setPluginPlaced acme.bare true
expect "a disabled plugin's widget is refused" "refused: placed=acme.tick reason=disabled" ipc shell setPluginPlaced acme.tick true
expect "the refusals leave the user file as it was" unchanged placement_same_as "$placement_refused"
expect "an id no plugin has is unknown for move" "unknown: acme.nowhere" ipc shell movePluginWidget acme.nowhere center 0
expect "a plugin without a bar widget is refused for move" "refused: moved=acme.bare reason=no-bar-widget" ipc shell movePluginWidget acme.bare center 0
expect "a disabled plugin's widget is refused for move" "refused: moved=acme.tick reason=disabled" ipc shell movePluginWidget acme.tick left 0
expect "an unknown section is refused for move" 'refused: section="top" want=left|center|right' ipc shell movePluginWidget acme.probe top 0
expect "a negative index is refused for move" 'refused: index=-1 want=integer>=0' ipc shell movePluginWidget acme.probe center -1
expect "the move refusals leave the user file as it was" unchanged placement_same_as "$placement_refused"
expect "enabling acme.tick after the refusals is allowed" ok ipc shell setPluginEnabled acme.tick true
expect_poll "acme.tick reads enabled after the refusals" True plugin_enabled acme.tick

expect "moving the fixture to the start of center is allowed" ok ipc shell movePluginWidget acme.probe center 0
expect_poll "the user file order follows the move to center" "$placement_want_start" placement_order
expect_poll "the rendered order follows the move to center" "$placement_drawn_start" placement_visual_order
expect "moving the fixture after the center widget is allowed" ok ipc shell movePluginWidget acme.probe center 2
expect_poll "the user file order follows the move within center" "$placement_want_after" placement_order
expect_poll "the rendered order follows the move within center" "$placement_drawn_after" placement_visual_order
expect "moving the fixture across sections is allowed" ok ipc shell movePluginWidget acme.probe left 0
expect_poll "the user file order follows the move to left" "$placement_want_left" placement_order
expect_poll "the rendered order follows the move to left" "$placement_drawn_left" placement_visual_order
expect "moving the fixture back to right is allowed" ok ipc shell movePluginWidget acme.probe right 0
expect_poll "the fixture is back in the right section after move tests" "$placement_want_right" placement_order

# An unchanged drop still must return the held widget to its section. The
# configuration writer publishes no change for this exact same slot.
placement_same_slot() {
  local x y tx ty barrier out_fd in_fd hold_pid last original_box
  nested_input_check "$sandbox/click" || return 1
  last="$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["bar"]["layout"]["right"])-1)' "$placement_file")" || return 1
  expect "the unchanged-drop fixture moves after every right entry" ok ipc shell movePluginWidget acme.probe right "$last"
  read -r x y < <(placement_point acme.probe) || return 1
  original_box="$(ipc smoke instanceGeometry "$(bar_key)" acme.probe)" || return 1
  geometry expect "the unchanged-drop fixture starts at the right edge" True probe_at_right_edge
  # Vertical motion activates the handler without selecting another x gap.
  tx="$x" ty="$((y + 12))"
  cp -- "$placement_file" "$sandbox/shell-before-same-slot.json"
  hover "$((x + 1))" "$y" || return 1
  coproc placement_same { "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$tx" "$ty" hold; }
  out_fd="${placement_same[0]}" in_fd="${placement_same[1]}" hold_pid="$placement_same_PID"
  read -r -t 10 barrier <&"$out_fd" || return 1
  [[ $barrier == "holding $tx $ty" ]] || return 1
  expect "the unchanged drop has an active original-slot preview" "[\"right\", $last]" placement_preview_slot
  printf '\n' >&"$in_fd"
  exec {in_fd}>&-
  read -r -t 10 barrier <&"$out_fd" || return 1
  wait "$hold_pid" || return 1
  exec {out_fd}<&-
  pointer_at="$tx $ty"
  expect_poll "the unchanged drop leaves rearrange mode" absent ipc smoke barDragGeometry "$(bar_key)"
  expect "the unchanged drop writes no configuration" unchanged placement_same_as "$sandbox/shell-before-same-slot.json"
  geometry expect_poll "the unchanged drop restores the original widget geometry" "$original_box" ipc smoke instanceGeometry "$(bar_key)" acme.probe
  geometry expect_poll "the unchanged drop restores the widget to the right edge" True probe_at_right_edge
}
placement_same_slot || fail "the unchanged drop press completes"

# The same held press opens the target gap before it writes. The probe
# retains QObject references, including the registered built-ins, so a
# rebuilt section cannot pass the identity check.
placement_live_gap() {
  local before_x="$1" drag_json tick_box opacity
  drag_json="$(ipc smoke barDragGeometry "$(bar_key)")" || return
  tick_box="$(ipc smoke instanceGeometry "$(bar_key)" acme.tick)" || return
  opacity="$(ipc smoke readInstance "$(bar_key)" acme.probe opacity)" || return
  py_reply 'import json,sys
state=json.load(sys.stdin); tick=json.loads(sys.argv[1]); old=float(sys.argv[2])
if not isinstance(state,dict): print("absent"); sys.exit()
print(json.dumps({"section":state["section"], "index":state["index"], "slid":abs(tick[0]-old)>1,
 "hidden":sys.argv[3]=="0",
 "gap":state["gap"][2]>0 and state["gap"][0]>=state["target"][0]-1}))' "$tick_box" "$before_x" "$opacity" <<<"$drag_json"
}
placement_held_preview() {
  local motion="$1" x y tx ty before_x barrier out_fd in_fd hold_pid reading sample motion_seen samples=()
  nested_input_check "$sandbox/click" || return 1
  read -r x y < <(placement_point acme.probe) || return 1
  read -r tx ty < <(placement_before acme.tick acme.probe) || return 1
  before_x="$(ipc smoke instanceGeometry "$(bar_key)" acme.tick | py_reply 'import json,sys; print(json.load(sys.stdin)[0])')" || return 1
  expect "the identity snapshot includes every mounted widget" '["acme.probe","acme.tick","vgs.clock","vgs.workspaces"]' ipc smoke rememberBarWidgets "$(bar_key)"
  hover "$((x + 1))" "$y" || return 1
  coproc placement_preview { "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$tx" "$ty" hold; }
  out_fd="${placement_preview[0]}" in_fd="${placement_preview[1]}" hold_pid="$placement_preview_PID"
  read -r -t 10 barrier <&"$out_fd" || return 1
  [[ $barrier == "holding $tx $ty" ]] || return 1
  # With the pointer held at its target, distinct successive local x
  # readings prove the neighbor glides rather than jumping into place.
  for reading in 1 2 3 4 5 6; do
    sample="$(ipc smoke readInstance "$(bar_key)" acme.tick x)" || return 1
    samples+=("$sample")
  done
  motion_seen="$(py_reply 'import json,sys; values=[json.loads(v) for v in sys.argv[1:]]; print("unreadable" if not all(isinstance(v,(int,float)) for v in values) else "moving" if any(a!=b for a,b in zip(values,values[1:])) else "still")' "${samples[@]}" <<<'{}')" || return 1
  printf '  held_motion expected=%s observed=%s samples=%s\n' "$motion" "$motion_seen" "${samples[*]}"
  geometry expect "the held neighbor's successive positions show $motion motion" "$motion" printf '%s\n' "$motion_seen"
  printf '  held_operation source=%s,%s target=%s,%s drag=%s frame=%s submap=%s pointer=%s profile=%s\n' "$x" "$y" "$tx" "$ty" "$(ipc smoke barDragGeometry "$(bar_key)")" "$(ipc smoke readInstance "$(bar_key)" acme.probe frameDragging)" "$(key_submap)" "$(hypr cursorpos)" "$(ipc shell listShellConfig)"
  for placement_held_id in acme.probe acme.tick vgs.clock; do
    printf '  held_geometry id=%s value=%s\n' "$placement_held_id" "$(ipc smoke descendantGeometry "$(bar_key)" "$placement_held_id")"
  done
  geometry expect_poll "the held widget draws nothing behind its drag image while the target widget slides around its gap" '{"section": "center", "index": 1, "slid": true, "hidden": true, "gap": true}' placement_live_gap "$before_x"
  expect "a held drag writes no configuration" unchanged placement_same_as "$sandbox/shell-before-live-drop.json"
  expect "the held preview keeps every widget object" '[]' ipc smoke barWidgetIdentities
  printf '\n' >&"$in_fd"
  exec {in_fd}>&-
  read -r -t 10 barrier <&"$out_fd" || return 1
  wait "$hold_pid" || return 1
  exec {out_fd}<&-
  pointer_at="$tx $ty"
  expect_poll "the release commits the order the gap showed" "$placement_want_before" placement_order
  geometry expect_poll "the release draws the complete order the gap showed" "$placement_drawn_before" placement_visual_order
  expect "the drop keeps the moved widget and every other widget object" '[]' ipc smoke barWidgetIdentities
  expect_poll "the release leaves rearrange mode" absent ipc smoke barDragGeometry "$(bar_key)"
  expect "the identity snapshot is released" ok ipc smoke forgetBarWidgets
}
cp -- "$placement_file" "$sandbox/shell-before-live-drop.json"
placement_motion_theme="$home/.config/vgshell/theme.json"
placement_motion_original_duration="$(ipc smoke themeValue motion.duration.normal)" || fail "the original motion duration is unreadable"
placement_motion_had_theme=false
if [[ -e $placement_motion_theme || -L $placement_motion_theme ]]; then
  [[ -f $placement_motion_theme && ! -L $placement_motion_theme ]] || { fail "the motion checks need a regular sandbox theme file"; return 1; }
  cp -p -- "$placement_motion_theme" "$sandbox/placement-motion-theme.json"
  placement_motion_had_theme=true
fi
placement_restore_motion_theme() {
  [[ $placement_motion_owned == true ]] || return 0
  if [[ $placement_motion_had_theme == true ]]; then
    cp -p -- "$sandbox/placement-motion-theme.json" "$placement_motion_theme.tmp" \
      && mv -T -- "$placement_motion_theme.tmp" "$placement_motion_theme" || return 1
  else
    rm -f -- "$placement_motion_theme" "$placement_motion_theme.tmp" || return 1
  fi
  placement_motion_owned=false
}
placement_motion_owned=true
smoke_row_abandon=(placement_restore_motion_theme)
printf '%s\n' '{"schemaVersion":1,"name":"bar-motion","tokens":{"motion":{"scale":4}}}' >"$placement_motion_theme.tmp"
mv -T -- "$placement_motion_theme.tmp" "$placement_motion_theme"
expect_poll "the slowed motion reaches the held widget check" 600 ipc smoke themeValue motion.duration.normal
placement_held_preview moving || fail "the held preview press completes"
expect "the fixture returns to right before the other pointer checks" ok ipc shell movePluginWidget acme.probe right 0
expect_poll "the fixture is back in right" "$placement_want_right" placement_order
if copy_tree placement-motion-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-motion-control "$sandbox"; then
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-motion-control" "$sandbox/placement-motion-control.log" || fail "the horizontal motion control shell starts"
  cp -- "$placement_file" "$sandbox/shell-before-live-drop.json"
  placement_held_preview still || fail "control: the same held preview press completes without horizontal animation"
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-motion-restored.log" || fail "the shell starts after the horizontal motion control"
else
  fail "the horizontal motion control could not prepare its copy"
fi
printf '%s\n' '{"schemaVersion":1,"name":"bar-motion-off","tokens":{"motion":{"scale":0}}}' >"$placement_motion_theme.tmp"
mv -T -- "$placement_motion_theme.tmp" "$placement_motion_theme"
expect_poll "Motion off reaches the held widget check" 0 ipc smoke themeValue motion.duration.normal
cp -- "$placement_file" "$sandbox/shell-before-live-drop.json"
placement_held_preview still || fail "Motion off keeps the held neighbours still"
expect "the fixture returns to right after Motion off" ok ipc shell movePluginWidget acme.probe right 0
expect_poll "Motion off restores the complete profile" "$placement_want_right" placement_order
if copy_tree placement-reduced-motion-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-reduced-motion-control "$sandbox"; then
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-reduced-motion-control" "$sandbox/placement-reduced-motion-control.log" || fail "the Motion off control shell starts"
  expect "control: Motion off remains selected" 0 ipc smoke themeValue motion.duration.normal
  cp -- "$placement_file" "$sandbox/shell-before-live-drop.json"
  placement_held_preview moving || fail "control: ignoring Motion off makes the held neighbours move"
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-reduced-motion-restored.log" || fail "the shell starts after the Motion off control"
else
  fail "the Motion off control could not prepare its copy"
fi
placement_restore_motion_theme
expect_poll "the original motion returns after the held checks" "$placement_motion_original_duration" ipc smoke themeValue motion.duration.normal

read -r tick_x tick_y < <(placement_before acme.tick acme.probe) || fail "the tick widget point is unreadable"
placement_drag_widget acme.probe "$tick_x" "$tick_y" || fail "dragging the fixture into center failed"
expect_poll "a pointer drag moves the fixture into center in the file" "$placement_want_before" placement_order
expect_poll "a pointer drag moves the fixture into center on the bar" "$placement_drawn_before" placement_visual_order
read -r tick_x tick_y < <(placement_point acme.tick) || fail "the tick widget point is unreadable after the first drag"
placement_drag_widget acme.probe "$((tick_x + 40))" "$tick_y" || fail "dragging the fixture within center failed"
expect_poll "a pointer drag reorders within center in the file" "$placement_want_after" placement_order
expect_poll "a pointer drag reorders within center on the bar" "$placement_drawn_after" placement_visual_order
read -r left_x left_y < <(placement_bar_left_inside) || fail "the point in the bar's left third is unreadable"
placement_drag_widget acme.probe "$left_x" "$left_y" || fail "dragging the fixture past workspaces in the left section failed"
expect_poll "a pointer drag moves the fixture after workspaces in the left section" "$placement_want_pointer_left" placement_order
geometry expect_poll "the pointer drop draws the fixture after workspaces" "$placement_drawn_pointer_left" placement_visual_order
expect "moving the fixture back into center is allowed" ok ipc shell movePluginWidget acme.probe center 2
expect_poll "the fixture is back after the center widget" "$placement_want_after" placement_order
# Outside the bar the drag goes on. Near the bar a release drops at the
# slot nearest the pointer along the bar; far from it the release asks to
# remove the widget, and only Remove changes the file.
placement_near_drop() {
  read -r below_x below_y < <(placement_bar_below_left) || fail "the point below the left third of the bar is unreadable"
  placement_drag_path acme.probe "$below_x" "$below_y" || fail "dragging the fixture below the bar failed"
}
expect "no window holds the keyboard for the empty-workspace drop" '[]' active_window
placement_near_drop
expect_poll "a drag released near below the bar's left third drops after workspaces in the file" "$placement_want_pointer_left" placement_order
geometry expect_poll "a drag released near below the bar's left third draws the fixture after workspaces" "$placement_drawn_pointer_left" placement_visual_order
expect_poll "the near drop releases keyboard capture" default key_submap
expect "the bar gives the keyboard back after an empty-workspace drop" left placement_keyboard_left
expect "the outside snapshot includes every widget" '["acme.probe","acme.tick","vgs.clock","vgs.workspaces"]' ipc smoke rememberBarWidgets "$(bar_key)"
placement_leave_return() {
  read -r far_x far_y < <(placement_bar_far_left) || fail "the point far below the bar is unreadable"
  read -r tick_x tick_y < <(placement_before acme.tick acme.probe) || fail "the point before tick is unreadable"
  placement_drag_path acme.probe "$far_x" "$far_y" "$tick_x" "$tick_y" || fail "the drag out of the bar and back failed"
}
expect "no window holds the keyboard for the empty-workspace drag out and back" '[]' active_window
placement_leave_return
expect_poll "a drag that leaves the bar and returns drops before tick in the file" "$placement_want_before" placement_order
geometry expect_poll "a drag that leaves the bar and returns draws the fixture before tick" "$placement_drawn_before" placement_visual_order
expect "the remove question is not open after a drop" false ipc smoke readInstance "$(bar_key)" acme.probe frameDialogOpen
cp -- "$placement_file" "$sandbox/shell-before-outside-drop.json"
placement_far_ask
expect_poll "the remove question opens with Cancel focused" '["Button","Cancel",false]' ipc smoke popupFocus "$(bar_key)" acme.probe
expect "the remove question writes nothing while it asks" unchanged placement_same_as "$sandbox/shell-before-outside-drop.json"
expect_poll "the far release releases keyboard capture" default key_submap
type_keys -k Return || fail "Return on the remove question failed"
expect_poll "Return on the focused Cancel closes the remove question" false ipc smoke readInstance "$(bar_key)" acme.probe frameDialogOpen
expect "the bar gives the keyboard back after the remove question closes" left placement_keyboard_left
expect "Cancel leaves the user file as it was" unchanged placement_same_as "$sandbox/shell-before-outside-drop.json"
geometry expect_poll "Cancel puts the fixture back before tick" "$placement_drawn_before" placement_visual_order
placement_far_ask
type_keys -k Escape || fail "Escape on the remove question failed"
expect_poll "Escape closes the remove question" false ipc smoke readInstance "$(bar_key)" acme.probe frameDialogOpen
expect "Escape leaves the user file as it was" unchanged placement_same_as "$sandbox/shell-before-outside-drop.json"
geometry expect_poll "Escape puts the fixture back before tick" "$placement_drawn_before" placement_visual_order
expect "the outside drags keep every widget object" '[]' ipc smoke barWidgetIdentities
expect "the outside snapshot is released" ok ipc smoke forgetBarWidgets
placement_held_far "a drag held far below the bar hides the held widget behind its drag image" 0 || fail "the drag held far below the bar completes"
expect "the held far drag writes nothing" unchanged placement_same_as "$sandbox/shell-before-outside-drop.json"
placement_far_ask
type_keys -k Tab -k Return || fail "Tab and Return on Remove failed"
placement_reads "Remove" false '[]'
expect_poll "Remove releases keyboard capture" default key_submap
expect "Show in bar restores the removed fixture" ok ipc shell setPluginPlaced acme.probe true
placement_reads "the restore after Remove" true '["right"]'
# With a window holding the keyboard, Hyprland keeps the press itself; the
# near drop still lands where the pointer points.
expect "Settings opens and holds the keyboard for the focused-window drop" ok ipc shell summon window vgs.settings '{"plugin":"acme.probe"}'
expect_poll "the Settings window holds the keyboard" true ipc smoke windowFocused window vgs.settings
placement_near_drop
expect_poll "a near drop with a focused window drops after workspaces in the file" "$placement_want_pointer_left" placement_order
expect "Settings closes after the focused-window drop" ok ipc shell hide window vgs.settings
expect "moving the fixture back after the center widget is allowed" ok ipc shell movePluginWidget acme.probe center 2
expect_poll "the fixture is back after the center widget after the outside drags" "$placement_want_after" placement_order
hypr_lua_save placement
printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true } })' >>"$home/.config/hypr/hyprland.lua"
expect "the nested instance reloads with keysym binds" ok hypr reload config-only
cp -- "$placement_file" "$sandbox/shell-before-escape-drop.json"
read -r tick_x tick_y < <(placement_point acme.tick) || fail "the tick widget point is unreadable before Escape"
placement_drag_escape acme.probe "$tick_x" "$tick_y" vgs:passthrough || fail "holding a drag and pressing Escape failed"
expect_poll "Escape during a drag ends frame dragging after release" false ipc smoke readInstance "$(bar_key)" acme.probe frameDragging
expect_poll "Escape during a drag keeps the rendered order" "$placement_drawn_after" placement_visual_order
expect "Escape during a drag leaves the user file as it was" unchanged placement_same_as "$sandbox/shell-before-escape-drop.json"
read -r far_x far_y < <(placement_bar_far_left) || fail "the point far below the bar is unreadable before Escape"
placement_drag_escape acme.probe "$far_x" "$far_y" vgs:passthrough || fail "holding a drag far below the bar and pressing Escape failed"
expect_poll "Escape on a drag held far below ends frame dragging after release" false ipc smoke readInstance "$(bar_key)" acme.probe frameDragging
expect "Escape on a drag held far below asks nothing" false ipc smoke readInstance "$(bar_key)" acme.probe frameDialogOpen
expect "Escape on a drag held far below leaves the user file as it was" unchanged placement_same_as "$sandbox/shell-before-escape-drop.json"
geometry expect_poll "Escape on a drag held far below keeps the rendered order" "$placement_drawn_after" placement_visual_order
hypr_lua_restore placement || fail "placement puts the harness hyprland.lua back"
expect "the nested instance reloads the harness hyprland.lua" ok hypr reload config-only
read_count tick_clicks_before "placement: tick clicks before" ipc smoke readInstance "$(bar_key)" acme.tick clicks
placement_click_widget acme.tick || fail "clicking acme.tick failed"
expect_poll "a click without movement reaches acme.tick" "$((tick_clicks_before + 1))" ipc smoke readInstance "$(bar_key)" acme.tick clicks
tick_clicks_before="$(ipc smoke readInstance "$(bar_key)" acme.tick clicks)" || fail "the tick click count is unreadable before a drag"
read_count tick_cancels_before "placement: tick cancels before drag" ipc smoke readInstance "$(bar_key)" acme.tick cancels
cp -- "$placement_file" "$sandbox/shell-before-tick-drag.json"
read -r below_x below_y < <(placement_below acme.tick) || fail "the point below acme.tick is unreadable"
tick_capture="$(placement_capture_generation)" || fail "the key capture count is unreadable before the tick drag"
placement_drag_widget acme.tick "$below_x" "$below_y" || fail "dragging acme.tick failed"
expect_poll "the tick drag's release ends its capture" released placement_capture_released "$tick_capture"
expect "a near drop under acme.tick's own slot writes nothing" unchanged placement_same_as "$sandbox/shell-before-tick-drag.json"
expect "a drag that starts on acme.tick emits no click" "$tick_clicks_before" ipc smoke readInstance "$(bar_key)" acme.tick clicks
expect "a drag that starts on acme.tick cancels its MouseArea" "$((tick_cancels_before + 1))" ipc smoke readInstance "$(bar_key)" acme.tick cancels
placement_right_click acme.probe || fail "right clicking the fixture failed"
expect_poll "a right click on a moved widget still opens its menu" true ipc smoke readInstance "$(bar_key)" acme.probe frameMenuOpen
type_keys -k Escape || fail "Escape on the frame menu failed"
expect_poll "Escape closes the frame menu" false ipc smoke readInstance "$(bar_key)" acme.probe frameMenuOpen
expect "moving the fixture back to right after pointer tests is allowed" ok ipc shell movePluginWidget acme.probe right 0
expect_poll "the fixture is back in the right section after pointer tests" "$placement_want_right" placement_order

expect "unplacing the fixture is allowed" ok ipc shell setPluginPlaced acme.probe false
placement_reads "the unplace" false '[]'
cp -- "$placement_file" "$sandbox/shell-before-unplaced-move.json"
expect "an unplaced widget is refused for move" "refused: moved=acme.probe reason=unplaced" ipc shell movePluginWidget acme.probe center 0
if cmp -s -- "$placement_file" "$sandbox/shell-before-unplaced-move.json"; then ok "the unplaced move refusal leaves the user file as it was"; else fail "the unplaced move refusal changed the user file"; fi
expect "placing the fixture is allowed" ok ipc shell setPluginPlaced acme.probe true
placement_reads "the place" true '["right"]'
expect "unplacing the fixture again is allowed" ok ipc shell setPluginPlaced acme.probe false
placement_reads "the second unplace" false '[]'

# The drawn switch: real clicks on the title row's Show in bar Switch.
placement_switch() { ipc smoke namedWindowGeometry window vgs.settings Switch settings-show-in-bar; }
placement_switch_click() {
  local rect x y
  rect="$(placement_switch)" || return 1
  [[ $rect == \[* ]] || { echo "placement_switch_click: no Show in bar switch: $rect" >&2; return 1; }
  read -r x y < <(at_centre window:Plugins "$rect") || return 1
  hover "$((x + 1))" "$y" || return $?
  click "$x" "$y"
}
settings_page_open acme.probe
expect_poll "the page reads the fixture unplaced" false placement_page
placement_switch_click || fail "the click on the Show in bar switch failed"
expect_poll "the switch places the widget in the user file" '["right"]' placement_sections
expect_poll "the switch puts the widget in every bar" '[true]' placement_in_bars
expect_poll "listPlugins reads the fixture enabled and placed after the switch" '[true, true]' placement_listed acme.probe
expect_poll "the page reads the fixture placed" true placement_page
placement_switch_click || fail "the second click on the Show in bar switch failed"
expect_poll "the switch takes the widget out of the user file" '[]' placement_sections
expect_poll "the switch takes the widget off every bar" '[false]' placement_in_bars
expect_poll "listPlugins reads the fixture enabled and unplaced after the switch" '[true, false]' placement_listed acme.probe
expect "the fixture's service is still built after the switch" True placement_service
# A widget-only plugin's Enabled switch is its placement: the same lookup
# that found the probe's switch finds none on acme.tick's page.
expect "Settings is summoned on acme.tick's page" ok ipc shell summon window vgs.settings '{"plugin":"acme.tick"}'
expect_poll "the Settings window shows acme.tick's page" '"acme.tick"' ipc smoke readInstance window vgs.settings page
expect_poll "a widget-only plugin's page draws no Show in bar" absent placement_switch
settings_page_close acme.probe

expect "placing the fixture before the restart check is allowed" ok ipc shell setPluginPlaced acme.probe true
expect "moving the fixture to left before restart is allowed" ok ipc shell movePluginWidget acme.probe left 0
expect_poll "the user file order is moved before restart" "$placement_want_left" placement_order
stop_shell
start_shell "$placement_tree" "$sandbox/placement-restart.log" || fail "the shell starts again for moved placement"
expect_poll "a restart keeps the moved file order" "$placement_want_left" placement_order
expect_poll "a restart keeps the moved rendered order" "$placement_drawn_left" placement_visual_order
expect "moving the fixture back to right after restart is allowed" ok ipc shell movePluginWidget acme.probe right 0
expect_poll "the fixture is back in the right section after restart" "$placement_want_right" placement_order

cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
expect_poll "the restored user file is ready for placement controls" "$placement_want_right" placement_order

# The cancel this change removed: a release outside the bar's box writes
# nothing, so the near drop reads red.
if copy_tree placement-outside-cancel-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-outside-cancel-control "$sandbox"; then
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-outside-cancel-control" "$sandbox/placement-outside-cancel-control.log" || fail "the outside cancel control shell starts"
  expect "control: the fixture starts after the center widget" ok ipc shell movePluginWidget acme.probe center 2
  expect_poll "control: the near drop starts from after the center widget" "$placement_want_after" placement_order
  control_capture="$(placement_capture_generation)" || fail "control: the key capture count is unreadable"
  placement_near_drop
  expect_poll "control: the cancelled near drop's release ends its capture" released placement_capture_released "$control_capture"
  expect "control: the old outside cancel makes the near drop keep the file order" "$placement_want_after" placement_order
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-outside-cancel-restored.log" || fail "the shell starts again after the outside cancel control"
else
  fail "the outside cancel control could not prepare its copy"
fi

# A grab that leaves the bar's keyboard interactivity alone leaves the bar
# holding the keyboard after the release on an empty workspace.
if copy_tree placement-keyboard-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-keyboard-control "$sandbox"; then
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-keyboard-control" "$sandbox/placement-keyboard-control.log" || fail "the keyboard control shell starts"
  expect "control: the fixture starts after the center widget" ok ipc shell movePluginWidget acme.probe center 2
  expect_poll "control: the near drop starts from after the center widget" "$placement_want_after" placement_order
  expect "control: no window holds the keyboard" '[]' active_window
  placement_near_drop
  expect_poll "control: the near drop still lands after workspaces" "$placement_want_pointer_left" placement_order
  expect "control: without the interactivity step the bar keeps the keyboard" kept placement_keyboard_left
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-keyboard-restored.log" || fail "the shell starts again after the keyboard control"
else
  fail "the keyboard control could not prepare its copy"
fi

# Without the focus grab and the OnDemand interactivity, either of which
# gives the bar the keyboard that Hyprland's held-button rule asks for,
# Hyprland ends the press at the bar's edge on the sandbox's empty
# workspace, so the drag out and back reads red.
if copy_tree placement-grab-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-grab-control "$sandbox"; then
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-grab-control" "$sandbox/placement-grab-control.log" || fail "the grab control shell starts"
  expect "control: the fixture starts after workspaces" ok ipc shell movePluginWidget acme.probe left 1
  expect_poll "control: the drag out and back starts after workspaces" "$placement_want_pointer_left" placement_order
  control_capture="$(placement_capture_generation)" || fail "control: the key capture count is unreadable"
  placement_leave_return
  expect_poll "control: the lost press ends its capture" released placement_capture_released "$control_capture"
  control_order="$(placement_order)" || fail "control: the order after the drag out and back is unreadable"
  if [[ $control_order != "$placement_want_before" ]]; then ok "control: without the focus grab the drag out and back reads red"; else fail "control: without the focus grab the drag out and back still dropped before tick"; fi
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-grab-restored.log" || fail "the shell starts again after the grab control"
else
  fail "the grab control could not prepare its copy"
fi

# A remove question that takes the keyboard's focus reason once its window
# is active draws the ring at open, so the no-ring check reads red.
if copy_tree placement-ring-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-ring-control "$sandbox"; then
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-ring-control" "$sandbox/placement-ring-control.log" || fail "the ring control shell starts"
  placement_far_ask
  expect_poll "control: the keyboard focus reason makes the no-ring reader see the ring" '["Button","Cancel",true]' ipc smoke popupFocus "$(bar_key)" acme.probe
  type_keys -k Escape || fail "control: Escape on the remove question failed"
  expect_poll "control: Escape closes the remove question" false ipc smoke readInstance "$(bar_key)" acme.probe frameDialogOpen
  expect "control: Escape on the remove question writes nothing" unchanged placement_same_as "$placement_saved"
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-ring-restored.log" || fail "the shell starts again after the ring control"
else
  fail "the ring control could not prepare its copy"
fi

if copy_tree placement-escape-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-escape-control "$sandbox"; then
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-escape-control" "$sandbox/placement-escape-control.log" || fail "the placement Escape control shell starts"
  hypr_lua_save placement-escape-control
  printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true } })' >>"$home/.config/hypr/hyprland.lua"
  expect "control Escape: the nested instance reloads with keysym binds" ok hypr reload config-only
  cp -- "$placement_file" "$sandbox/shell-before-escape-control.json"
  read -r tick_x tick_y < <(placement_point acme.tick) || fail "control Escape: the tick widget point is unreadable"
  placement_drag_escape acme.probe "$tick_x" "$tick_y" default || fail "control Escape: holding a drag and pressing Escape failed"
  expect_poll "control Escape: without drag capture the release drops the widget" changed placement_same_as "$sandbox/shell-before-escape-control.json"
  hypr_lua_restore placement-escape-control || fail "control Escape: placement puts the harness hyprland.lua back"
  expect "control Escape: the nested instance reloads the harness hyprland.lua" ok hypr reload config-only
  # A fresh layer can miss the first press under a resting pointer.
  read -r below_x below_y < <(placement_bar_below_left) || fail "control Escape: the point below the bar is unreadable before restart"
  hover "$below_x" "$below_y" || fail "control Escape: resting the pointer below the bar failed"
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-escape-control-restored.log" || fail "the shell starts again after the Escape control"
else
  fail "the Escape control could not prepare its copy"
fi

if copy_tree placement-drag-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-drag-control "$sandbox"; then
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-drag-control" "$sandbox/placement-drag-control.log" || fail "the placement drag control shell starts"
  read_count tick_presses_before "placement: control tick presses before" ipc smoke readInstance "$(bar_key)" acme.tick presses
  read -r left_x left_y < <(placement_bar_left_inside) || fail "control: the point in the bar's left third is unreadable"
  placement_drag_widget acme.tick "$left_x" "$left_y" || fail "control: dragging acme.tick into the left third failed"
  expect_poll "control: the pointer still reached acme.tick without frame drag" "$((tick_presses_before + 1))" ipc smoke readInstance "$(bar_key)" acme.tick presses
  expect "control: a BarWidget without frame drag writes nothing for an in-bar drop" unchanged placement_same_as "$placement_saved"
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-drag-control-restored.log" || fail "the shell starts again after the drag control"
else
  fail "the placement drag control could not prepare its copy"
fi

# ThemeLogic admits 10 s before scaling. At scale 4 an inCubic slide
# travels at most 1/64 of its distance during the 10 s pass-through lease.
placement_slow_center_motion() {
  placement_motion_owned=true
  if ! python3 - "$placement_motion_theme" "$placement_motion_had_theme" >"$placement_motion_theme.tmp" <<'PY'
import json, sys
path, had_theme = sys.argv[1:]
theme = {"schemaVersion": 1, "name": "bar-slide", "tokens": {}}
if had_theme == "true":
    with open(path, encoding="utf-8") as saved:
        theme = json.load(saved)
motion = theme.setdefault("tokens", {}).setdefault("motion", {})
motion["scale"] = 4
motion.setdefault("duration", {})["normal"] = 10000
motion.setdefault("easing", {})["standard"] = "inCubic"
print(json.dumps(theme))
PY
  then
    return 1
  fi
  mv -T -- "$placement_motion_theme.tmp" "$placement_motion_theme"
}

# The gap moves before the last pointer motion. The control picks its slot
# from the neighbours' drawn boxes while the stock shell uses settled boxes.
if copy_tree placement-slide-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-slide-control "$sandbox"; then
  stop_shell
  placement_slow_center_motion || { fail "the slow center theme could not be written"; return 1; }
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-slide.log" || fail "the slow slide shell starts"
  expect_poll "the slow slide receives the long duration" 40000 ipc smoke themeValue motion.duration.normal
  placement_slide_easing="$(ipc smoke themeValue easings.inCubic)" || fail "the slow-start easing is unreadable"
  expect "the slow slide uses the slow-start easing" "$placement_slide_easing" ipc smoke themeValue motion.easing.standard
  placement_held_workspaces stepped '["center", 1]' "slow slide: the workspaces preview selects before its plugin neighbour while the neighbours slide" "slow slide: " || fail "the slow slide held pointer move completes"
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-slide-control" "$sandbox/placement-slide-control.log" || fail "the slide control starts"
  expect_poll "the slide control receives the long duration" 40000 ipc smoke themeValue motion.duration.normal
  expect "the slide control uses the slow-start easing" "$placement_slide_easing" ipc smoke themeValue motion.easing.standard
  placement_held_workspaces stepped '["center", 2]' "control: a slot read from the neighbours' drawn boxes makes the same reader name the slot after the plugin neighbour" "control: " || fail "control: the held pointer move over drawn boxes completes"
  stop_shell
  placement_restore_motion_theme
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-slide-restored.log" || fail "the shell starts after the slide control"
  expect_poll "the original motion returns after the slide control" "$placement_motion_original_duration" ipc smoke themeValue motion.duration.normal
else
  fail "the slide control could not prepare its copy"
fi

# A side zone that does not fit scrolls by whole widgets, and a dragged
# widget held past the widgets it shows steps it there, one widget every
# bar.scroll.hold, with no pointer motion. Separators crowd a side zone
# until five of them do not fit: after the left section's entries, so the
# left zone rests at its start with a > button, and before the right
# section's, so the right zone rests at its end with a < button. The
# helpers read the zone placement_edge_side names, left or right.
# placement_edge_zone reads that zone: its view's x and width on the
# screen, the bar's middle line, whether a button shows at each end, and
# whether its scroll has finished drawing.
placement_edge_side=left
placement_edge_zone() {
  local key bar zones
  key="$(bar_key)" && bar="$(ipc smoke instanceGeometry "$key" vgs.bar)" \
    && zones="$(ipc smoke itemValues "$key" vgs.bar Zone objectName,x,width,room,moreBefore,moreAfter,scroll,drawnScroll)" || return 1
  py_reply 'import json,sys
bar=json.loads(sys.argv[1]) if sys.argv[1].startswith("[") else None
zone=[z for z in json.load(sys.stdin) if z["objectName"]=="bar-zone-"+sys.argv[2]]
if bar is None or not zone: print("absent"); sys.exit()
z=zone[0]
print(json.dumps({"x":bar[0]+z["x"],"y":bar[1]+bar[3]/2,"width":z["width"],"room":z["room"],"start":z["moreBefore"],"end":z["moreAfter"],"settled":abs(z["scroll"]-z["drawnScroll"])<0.5}))' "$bar" "$placement_edge_side" <<<"$zones"
}
# The ends a crowded zone rests with: a left zone at its start, a right
# zone at its end.
placement_edge_rest() { if [[ $placement_edge_side == left ]]; then echo '[false, true, true]'; else echo '[true, false, true]'; fi; }
placement_edge_ends() { placement_edge_zone | py_reply 'import json,sys; z=json.load(sys.stdin); print(json.dumps([z["start"],z["end"],z["settled"]]))'; }
# placement_edge_point start|middle|end: a point on the bar's middle line
# two pixels inside that end of the zone's view, past every shown widget's
# middle and on the button there, or at the view's middle.
placement_edge_point() {
  placement_edge_zone | py_reply 'import json,sys; z=json.load(sys.stdin); print("%d %d" % ({"start":z["x"]+2,"middle":z["x"]+z["width"]/2,"end":z["x"]+z["width"]-2}[sys.argv[1]],z["y"]))' "$1"
}
# The separators that leave at least five outside the zone's room, from
# the room its widgets leave now and a separator's width with the bar's
# gap.
placement_edge_count() {
  local inset line gap
  inset="$(ipc smoke themeValue bar.spacer.inset)" && line="$(ipc smoke themeValue divider.thickness)" && gap="$(ipc smoke themeValue bar.gap)" || return 1
  placement_edge_zone | py_reply 'import json,sys; z=json.load(sys.stdin); inset,line,gap=(float(v) for v in sys.argv[1:]); print(max(5,int((z["room"]-z["width"])//(2*inset+line+gap))+5))' "$inset" "$line" "$gap"
}
# placement_edge_plant COUNT: COUNT separators after the user file's left
# entries or before its right ones, under names no entry holds.
placement_edge_plant() {
  python3 -c 'import json,os,sys
path,count,side=sys.argv[1],int(sys.argv[2]),sys.argv[3]; config=json.load(open(path)); layout=config["bar"]["layout"]
held={e["id"] for s in layout.values() for e in s}
free=[{"id":i} for i in ("vgs.bar/separator-%d" % n for n in range(1,count+len(held)+1)) if i not in held][:count]
layout[side]=layout[side]+free if side=="left" else free+layout[side]
with open(path+".tmp","w") as out: json.dump(config,out)
os.replace(path+".tmp",path)' "$placement_file" "$1" "$placement_edge_side"
}
# The zone section's first and last slots, as Plugins.dragMove counts them:
# over the entries without the fixture. The left section's first is the
# slot before the workspaces, the right section's the slot before its
# first separator.
placement_edge_slots() {
  ipc shell listShellConfig | py_reply 'import json,sys; side=sys.argv[1]; ids=[e["id"] for e in json.load(sys.stdin)["bar"]["layout"][side] if e["id"]!="acme.probe"]; print("%d %d" % (ids.index("vgs.workspaces") if side=="left" else 0,len(ids)))' "$placement_edge_side"
}
# The text of each tooltip the bar shows open now, one a line, the held
# widget's own included: the core parents it to the bar for the drag.
placement_edge_open_tips() {
  ipc smoke itemValues "$(bar_key)" vgs.bar Tooltip opened,text | py_reply 'import json,sys; [print(t["text"]) for t in json.load(sys.stdin) if t["opened"]]'
}
# `opened` once a tooltip of the bar is open, else `none`.
placement_edge_tip_open() { if [[ -n $(placement_edge_open_tips) ]]; then echo opened; else echo none; fi; }
# `opened` when placement_edge_reach saw a tooltip open during the last
# held drag, else `none`; placement_edge_tip_note prints the texts it saw.
placement_edge_tip_file="$sandbox/placement-edge-tips"
placement_edge_tips() { if [[ -s $placement_edge_tip_file ]]; then echo opened; else echo none; fi; }
placement_edge_tip_note() { printf '  placement-tips seen=[%s] label=%s\n' "$(sort -u -- "$placement_edge_tip_file" | paste -sd, -)" "$1"; }
# placement_edge_hold X: a held drag of the fixture from its centre to the
# zone's middle, then to X on the bar's middle line, and no motion after
# it. The zones keep their room while the drag is held, so the zone's
# ends stay where placement_edge_point read them. The drag's pipes are
# placement_edge_out and placement_edge_in, its pid placement_edge_pid, and
# the clock at its press, in ms, placement_edge_pressed.
placement_edge_hold() {
  local x y mx line
  nested_input_check "$sandbox/click" || return 1
  read -r x y < <(placement_point acme.probe) && read -r mx _ < <(placement_edge_point middle) || return 1
  hover "$((x + 1))" "$y" || return 1
  : >"$placement_edge_tip_file"
  placement_edge_to="$1 $y"
  placement_edge_pressed="$(now_ms)"
  coproc placement_edge_press { "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$mx" "$y" "$1" "$y" hold; }
  placement_edge_out="${placement_edge_press[0]}" placement_edge_in="${placement_edge_press[1]}" placement_edge_pid="$placement_edge_press_PID"
  read -r -t 10 line <&"$placement_edge_out" && [[ $line == "holding $1 $y" ]]
}
placement_edge_release() {
  local line status=0
  printf '\n' >&"$placement_edge_in" || status=1
  exec {placement_edge_in}>&-
  read -r -t 10 line <&"$placement_edge_out" || status=1
  wait "$placement_edge_pid" || status=1
  exec {placement_edge_out}<&-
  pointer_at="$placement_edge_to"
  return "$status"
}
# placement_edge_sample SLOT [sliding]: judge the preview and, when asked,
# require the same sample to show a drawn section away from its settled x.
placement_edge_sample() {
  local key
  key="$(bar_key)" || return 1
  ipc smoke barDragGeometry "$key" | py_reply 'import json,sys
sample=json.load(sys.stdin)
if sample["section"]!=sys.argv[1]: print("elsewhere")
elif sys.argv[3] and "edgeMotion" not in sample: print("motion-absent")
elif sys.argv[3] and abs(sample["edgeMotion"][0]-sample["edgeMotion"][1])<0.5: print("settled")
else: print("reached" if sample["index"]==int(sys.argv[2]) else "short")' "$placement_edge_side" "$1" "${2:-}"
}
# placement_edge_reach SLOT DEPTH [sliding]: `reached` once the held
# drag's preview names SLOT, or `short` for a different slot at the bound
# smoke_poll_tries gives DEPTH. A requested slide must be present in the
# deciding sample. The bound is time since the press, never a count of
# reads: Hyprland ends a held drag's key capture
# HyprlandLayer.KEY_PASSTHROUGH.timeoutMs, 10 s, after it began and the
# shell then cancels the drag, so a control, whose poll runs to its 5 s
# bound, takes its last reading and releases while the drag is still held.
# Counted as 25 reads that poll took 14.7 s to 17.1 s at a 1-minute load of
# 65 to 95 (this row under stress-ng --cpu 32 on 32 threads, 2026-10-10,
# VGS-1291), and read a drag the shell had cancelled at 10.0 s.
# Each poll adds the tooltips open then to placement_edge_tips.
placement_edge_reach() {
  local got bound
  smoke_poll_tries 200 "$2"
  bound=$((placement_edge_pressed + smoke_poll_n * 200))
  while :; do
    placement_edge_open_tips >>"$placement_edge_tip_file" || return 1
    got="$(placement_edge_sample "$1" "${3:-}")" || return 1
    [[ $got != reached ]] || break
    (( $(now_ms) < bound )) || break
    sleep 0.2
  done
  [[ $got != absent ]] || got=no-drag
  printf '%s\n' "$got"
}
# placement_edge_scrolls start|end DEPTH: True once the zone shows no
# button at that end, having scrolled all the way there, or False at the
# bound smoke_poll_tries gives DEPTH.
placement_edge_scrolls() {
  local got
  smoke_poll_tries 200 "$2"
  for _ in $(seq 1 "$smoke_poll_n"); do
    got="$(placement_edge_zone | py_reply 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1")" || return 1
    [[ $got == False ]] && { echo True; return; }
    sleep 0.2
  done
  echo False
}
# Where the user file's zone section holds the fixture: `last`, `first` on
# the section's first slot, placement_edge_first, `inner` anywhere else in
# it, or `away`.
placement_edge_dropped() {
  python3 -c 'import json,sys; ids=[e["id"] for e in json.load(open(sys.argv[1]))["bar"]["layout"][sys.argv[2]]]
at=ids.index("acme.probe") if "acme.probe" in ids else -1
print("away" if at<0 else "last" if at==len(ids)-1 else "first" if at==int(sys.argv[3]) else "inner")' "$placement_file" "$placement_edge_side" "$placement_edge_first"
}
# placement_edge_held END SLOT DEPTH REACH LABEL [sliding]: hold the fixture
# at the zone's END, start or end, then release. LABEL holds when the
# preview reads REACH for SLOT and, if asked, the section is sliding.
placement_edge_held() {
  local x y
  read -r x y < <(placement_edge_point "$1") || { fail "$5: the $placement_edge_side zone's $1 is unreadable"; return; }
  placement_edge_hold "$x" || { fail "$5: the held drag reaches the $placement_edge_side zone's $1"; return; }
  expect "$5" "$4" placement_edge_reach "$2" "$3" "${6:-}"
  placement_edge_release || fail "$5: the held drag releases"
  expect_poll "$5: the release leaves rearrange mode" absent ipc smoke barDragGeometry "$(bar_key)"
}
# placement_edge_leave DEPTH WANT LABEL: the fixture held at the left
# zone's end, then moved to the zone's middle and held there; LABEL holds
# when the zone reads WANT for having scrolled to its end. Then the release.
placement_edge_leave() {
  local x y mx my
  read -r x y < <(placement_edge_point end) && read -r mx my < <(placement_edge_point middle) || { fail "$3: the left zone is unreadable"; return; }
  placement_edge_hold "$x" && hover "$mx" "$my" || { fail "$3: the held drag leaves the left zone's end"; return; }
  placement_edge_to="$mx $my"
  expect "$3" "$2" placement_edge_scrolls end "$1"
  placement_edge_release || fail "$3: the held drag releases"
  expect_poll "$3: the release leaves rearrange mode" absent ipc smoke barDragGeometry "$(bar_key)"
}
# placement_edge_start NAME: the shell from the copy NAME over the layout
# crowded at placement_edge_side, its zone at rest.
placement_edge_start() {
  stop_shell
  cp -- "$sandbox/shell-placement-edge-$placement_edge_side.json" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-$1" "$sandbox/$1.log" || { fail "the $1 copy starts"; return 1; }
  geometry expect_poll "$1: the crowded $placement_edge_side zone rests" "$(placement_edge_rest)" placement_edge_ends
}
placement_edge_separators="$(placement_edge_count)" || fail "the left zone's room is unreadable"
placement_edge_plant "$placement_edge_separators" || fail "the separators are planted in the left section"
cp -- "$placement_file" "$sandbox/shell-placement-edge-left.json"
geometry expect_poll "the crowded left zone clips and rests at its start" '[false, true, true]' placement_edge_ends
read -r placement_edge_first placement_edge_last < <(placement_edge_slots) || fail "the left section's slots are unreadable"
placement_edge_held end "$placement_edge_last" 1 reached "a drag held at the clipped zone's end reaches the left section's last slot"
expect "no tooltip opens during the drag held at the left zone's end" none placement_edge_tips
expect_poll "the release at the end lands the fixture last in the left section" last placement_edge_dropped
geometry expect_poll "the held drag left the zone at its end" '[true, false, true]' placement_edge_ends
# The fixture is now the zone's last widget; held at the < button it
# steps the zone back to its start.
placement_edge_held start "$placement_edge_first" 1 reached "a drag held at the clipped zone's start reaches the slot before the workspaces"
expect_poll "the release at the start lands the fixture before the workspaces" first placement_edge_dropped
geometry expect_poll "the held drag left the zone at its start" '[false, true, true]' placement_edge_ends
placement_edge_leave 0 False "a drag that left the zone's end steps the zone no further"
# Controls. A copy whose hold timer never runs stays on the slot the last
# motion picked and drops there. A zone whose lag animates for a minute
# still reaches the last slot, since each step reads the slot from where
# the section settles. It still slides when that slot is read, as does
# the control that reads the drawn place and stays short. The control
# ending its slide on every scroll change stands settled. A copy that
# keeps the end it once stood past steps on after the drag has left it.
placement_edge_slide_pid=""
placement_edge_hold_slide() {
  local key reply
  key="$(bar_key)" || return 1
  placement_edge_slide_pid="$shell_qs_pid"
  if reply="$(ipc smoke holdBarEdgeSlide "$key" "bar-zone-$placement_edge_side")" && [[ $reply == held ]]; then return 0; fi
  fail "the $placement_edge_side zone's slide does not take the held duration: ${reply:-unreadable}"
  return 1
}
placement_edge_release_slide() {
  local reply
  [[ -n $placement_edge_slide_pid ]] || return 0
  if [[ -n ${shell_pid:-} && ${shell_qs_pid:-} == "$placement_edge_slide_pid" ]]; then
    if ! reply="$(ipc smoke releaseBarEdgeSlide)" || [[ $reply != ok ]]; then
      fail "the held zone slide could not be released: ${reply:-unreadable}"
      return 1
    fi
  fi
  placement_edge_slide_pid=""
}
placement_edge_abandon() {
  local ipc_timeout_log="$sandbox/rows/placement.edge-restore.ipc-timeout.log" status=0
  : >"$ipc_timeout_log" || status=1
  placement_edge_release_slide || status=1
  placement_restore_motion_theme || status=1
  return "$status"
}
smoke_row_abandon=(placement_edge_abandon)
if copy_tree placement-edge-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-edge-control "$sandbox" \
  && copy_tree placement-edge-slide-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-edge-slide-control "$sandbox" \
  && copy_tree placement-edge-snap-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-edge-snap-control "$sandbox" \
  && copy_tree placement-edge-leave-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-edge-leave-control "$sandbox"; then
  if placement_edge_start placement-edge-control; then
    placement_edge_held end "$placement_edge_last" 0 short "control: without the hold timer the held drag stays short of the last slot"
    expect_poll "control: without the hold timer the release lands the fixture short of the last slot" inner placement_edge_dropped
  fi
  if placement_edge_start placement; then
    placement_edge_hold_slide || return 1
    placement_edge_held end "$placement_edge_last" 1 reached "slow slide: the held drag reaches the last slot while the zone still slides" sliding
    expect_poll "slow slide: the release lands the fixture last in the left section" last placement_edge_dropped
    geometry expect "slow slide: the zone still slides after its last step" '[true, false, false]' placement_edge_ends
    placement_edge_release_slide || return 1
  fi
  if placement_edge_start placement-edge-slide-control; then
    placement_edge_hold_slide || return 1
    placement_edge_held end "$placement_edge_last" 0 short "control: a slot read from the section's drawn place stays short while the zone still slides" sliding
    expect_poll "control: over the section's drawn place the release lands the fixture short of the last slot" inner placement_edge_dropped
    placement_edge_release_slide || return 1
  fi
  if placement_edge_start placement-edge-snap-control; then
    placement_edge_hold_slide || return 1
    placement_edge_held end "$placement_edge_last" 1 reached "control: a zone that ends its slide on a scroll change still reaches the last slot"
    geometry expect_poll "control: a zone that ends its slide on a scroll change stands settled after its last step" '[true, false, true]' placement_edge_ends
    placement_edge_release_slide || return 1
  fi
  placement_edge_start placement-edge-leave-control \
    && placement_edge_leave 1 True "control: a copy that keeps the end it stood past steps the zone to its end after the drag left"
else
  fail "the left-zone controls could not prepare their copies"
fi
stop_shell
cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
start_shell "$placement_tree" "$sandbox/placement-edge-restored.log" || fail "the shell starts after the edge controls"

# The right zone takes its own path through the same code: its scroll
# counts from its bar edge and its section stands from the zone's right
# end. Over a right zone crowded before its widgets, a drag held at the <
# button steps the zone to its start and drops on the section's first
# slot, and one held at the > button steps it back and drops last. While
# a drag is held no tooltip opens, neither the button's under the pointer
# nor the held widget's own, and at rest the > button's tooltip opens on
# hover. A drag from the right section held over the bar's middle stands
# its preview gap in the centre, and neither zone's room changes.
# placement_room_reading LABEL: the fixture held over the bar's middle
# until its preview stands in the centre section; `steady` when both
# zones read the room they read before the drag, else `changed`. Both
# readings are printed. Then the release.
placement_edge_rooms() { ipc smoke itemValues "$(bar_key)" vgs.bar Zone objectName,room | py_reply 'import json,sys; print(json.dumps({z["objectName"]:z["room"] for z in json.load(sys.stdin)}, sort_keys=True))'; }
placement_preview_section() { placement_preview_slot | py_reply 'import json,sys; s=sys.stdin.read().strip(); print(json.loads(s)[0] if s.startswith("[") else s)'; }
placement_room_reading() {
  local before during x
  before="$(placement_edge_rooms)" && x="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar | py_reply 'import json,sys; b=json.load(sys.stdin); print(int(b[0]+b[2]/2))')" || { fail "$1: the zones' room is unreadable"; return; }
  placement_edge_hold "$x" || { fail "$1: the held drag reaches the bar's middle"; return; }
  expect_poll "$1: the preview gap stands in the centre section" center placement_preview_section
  during="$(placement_edge_rooms)" || fail "$1: the zones' room during the drag is unreadable"
  printf '  placement-room before=%s during=%s label=%s\n' "$before" "$during" "$1"
  if [[ $before == "$during" ]]; then echo steady >"$sandbox/placement-room"; else echo changed >"$sandbox/placement-room"; fi
  placement_edge_release || fail "$1: the held drag releases"
  expect_poll "$1: the release leaves rearrange mode" absent ipc smoke barDragGeometry "$(bar_key)"
}
placement_edge_side=right
placement_edge_separators="$(placement_edge_count)" || fail "the right zone's room is unreadable"
placement_edge_plant "$placement_edge_separators" || fail "the separators are planted in the right section"
cp -- "$placement_file" "$sandbox/shell-placement-edge-right.json"
geometry expect_poll "the crowded right zone clips and rests at its end" '[true, false, true]' placement_edge_ends
read -r placement_edge_first placement_edge_last < <(placement_edge_slots) || fail "the right section's slots are unreadable"
placement_edge_held start "$placement_edge_first" 1 reached "a drag held at the clipped right zone's start reaches the right section's first slot"
expect "no tooltip opens during the drag held at the right zone's start" none placement_edge_tips
expect_poll "the release at the right zone's start lands the fixture first in the right section" first placement_edge_dropped
geometry expect_poll "the held drag left the right zone at its start" '[false, true, true]' placement_edge_ends
read -r placement_tip_x placement_tip_y < <(placement_edge_point end) && hover "$placement_tip_x" "$placement_tip_y" || fail "the pointer reaches the right zone's > button"
expect_poll "at rest the > button's tooltip opens on hover" opened placement_edge_tip_open
rest_pointer || fail "the pointer leaves the bar"
placement_edge_held end "$placement_edge_last" 1 reached "a drag held at the clipped right zone's end reaches the right section's last slot"
expect_poll "the release at the right zone's end lands the fixture last in the right section" last placement_edge_dropped
geometry expect_poll "the held drag left the right zone at its end" '[true, false, true]' placement_edge_ends
placement_room_reading "a drag from the right section held over the centre"
expect "a side zone's room holds while the preview gap stands in the centre" steady cat "$sandbox/placement-room"
# Controls. In a copy whose right zone scrolls as a left zone does, the
# zone never shows the section's first widget whole, so a drag held at its
# start stays short of the first slot and drops there. A copy whose held drag
# takes no share of OverlayState and whose zones follow the centre during
# a drag opens the < button's tooltip during the hold, and the preview gap
# in the centre narrows the zones.
if copy_tree placement-edge-right-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-edge-right-control "$sandbox" \
  && copy_tree placement-tip-room-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-tip-room-control "$sandbox"; then
  if placement_edge_start placement-edge-right-control; then
    placement_edge_held start "$placement_edge_first" 0 short "control: a right zone scrolled as a left zone stays short of the first slot"
    expect_poll "control: in a right zone scrolled as a left zone the release lands the fixture short of the first slot" inner placement_edge_dropped
  fi
  if placement_edge_start placement-tip-room-control; then
    placement_edge_held start "$placement_edge_first" 1 reached "control: a drag held at the right zone's start with no tooltip share reaches the first slot"
    expect "control: with no tooltip share the < button's tooltip opens during the hold" opened placement_edge_tips
    placement_edge_tip_note "control: no tooltip share"
    placement_room_reading "control: a drag held over the centre with zones that follow it"
    expect "control: zones that follow the centre change their room while the preview gap stands there" changed cat "$sandbox/placement-room"
  fi
else
  fail "the right-zone controls could not prepare their copies"
fi
placement_edge_side=left
stop_shell
cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
start_shell "$placement_tree" "$sandbox/placement-edge-right-restored.log" || fail "the shell starts after the right zone controls"

# The foreign plugin's ID ends in gap-1 after eight characters, the
# length of vgs.bar/. Removing the prefix filter registers that stock gap.
placement_foreign_builtin_state() {
  ipc shell built | py_reply 'import json,sys; bars=[rows for host,rows in json.load(sys.stdin).items() if host.startswith("bar:")]; states={(any(r.get("id")=="vgs.bar/gap-1" for r in rows),any(r.get("id")=="acme.xyzgap-1" for r in rows)) for rows in bars}; print(json.dumps(sorted(states)) if bars else "absent")'
}
placement_remove_catalogue_fixture() {
  rm -rf -- "$home/.config/vgshell/plugins/acme.xyzgap-1"
}
local placement_catalogue_dir="$home/.config/vgshell/plugins/acme.xyzgap-1"
[[ ! -e $placement_catalogue_dir && ! -L $placement_catalogue_dir ]] || { fail "the catalogue suffix fixture path is occupied"; return 1; }
expect_builtins "no stock gap is placed before the foreign catalogue check" '[]'
smoke_row_abandon=(placement_remove_catalogue_fixture)
install_plugin_copy acme.tick acme.xyzgap-1 "Catalogue suffix fixture"
rescan "the private catalogue suffix plugin is discovered"
expect_poll "the private catalogue suffix fixture is enabled" True plugin_enabled acme.xyzgap-1
expect "the foreign plugin has an ordinary placement" ok ipc shell setPluginPlaced acme.xyzgap-1 true
expect_poll "the bar rejects a foreign ID with its stock gap suffix" '[[false, true]]' placement_foreign_builtin_state
if copy_tree placement-catalogue-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-catalogue-control "$sandbox"; then
  stop_shell
  start_shell "$sandbox/tree-placement-catalogue-control" "$sandbox/placement-catalogue-control.log" || fail "the independent bar catalogue control starts"
  expect_poll "control: removing the bar prefix filter makes its registration reader reject the foreign ID" '[[true, true]]' placement_foreign_builtin_state
else
  fail "the independent bar catalogue control could not prepare its copy"
fi
stop_shell
placement_remove_catalogue_fixture
smoke_row_abandon=()
user_config_restore "$placement_saved" || return 1
start_shell "$placement_tree" "$sandbox/placement-catalogue-restored.log" || fail "the shell starts after the independent catalogue control"
expect_builtins "restoring the stock profile leaves no spacer registrations" '[]'

if copy_tree placement-rebuild-control "$placement_tree" \
  && python3 -B "$repo/scripts/smoke/mutate.py" placement-rebuild-control "$sandbox"; then
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$sandbox/tree-placement-rebuild-control" "$sandbox/placement-rebuild-control.log" || fail "the rebuild control shell starts"
  expect_poll "control: the fixture is mounted before its snapshot" '[true]' placement_in_bars
  expect "control: the identity snapshot includes the widgets" '["acme.probe","acme.tick","vgs.clock","vgs.workspaces"]' ipc smoke rememberBarWidgets "$(bar_key)"
  read -r tick_x tick_y < <(placement_before acme.tick acme.probe) || fail "control: the target point is unreadable"
  placement_drag_widget acme.probe "$tick_x" "$tick_y" || fail "control: the pointer drop completes"
  expect_poll "control: the rebuild still commits the same order" "$placement_want_before" placement_order
  expect "control: restoring the rebuild makes the object check red" '["acme.probe","acme.tick","vgs.clock","vgs.workspaces"]' ipc smoke barWidgetIdentities
  expect "control: the identity snapshot is released" ok ipc smoke forgetBarWidgets
  placement_reorder_spacers "control: " "control: rebuilding builtin delegates makes the object check red" \
    '["acme.probe","acme.tick","vgs.bar/gap-1","vgs.bar/separator-1","vgs.clock","vgs.workspaces"]' || return 1
  stop_shell
  cp -- "$placement_saved" "$placement_file.tmp" && mv -T -- "$placement_file.tmp" "$placement_file"
  start_shell "$placement_tree" "$sandbox/placement-rebuild-restored.log" || fail "the shell starts after the rebuild control"
else
  fail "the rebuild control could not prepare its copy"
fi

stop_shell || return 1
user_config_restore "$placement_entry" || { fail "placement: the stock profile could not be restored"; return 1; }
start_shell "$repo" "$sandbox/placement-stock-restored.log" || return 1
expect_poll "the restored user file places the fixture again" '[true, true]' placement_listed acme.probe
expect_poll "the restored fixture widget is in every bar" '[true]' placement_in_bars
expect "the stock user file is restored byte for byte" unchanged placement_same_as "$placement_entry"
