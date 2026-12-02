# Sourced by scripts/sandbox-shots.sh.

scene_tooltips_ships() { scene_ships bar; }

scene_tooltips_plan() {
  need_setup launcher panels bar tooltips
}

scene_tooltips_setup() {
      # Every first-party plugin with a bar widget, enabled and placed; the
      # requirement notices that raises close before any shot.
      local_sync_stand_ins "$sandbox/local-sync-tooltips" || fail "the Local Sync stand-ins for the tooltips could not be written"
      for id in "${tooltip_widgets[@]}"; do
        expect "enabling $id for its tooltip is allowed" ok ipc shell setPluginEnabled "$id" true
        expect "$id is placed for its tooltip" ok ipc shell setPluginPlaced "$id" true
      done
      for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
      for _ in $(seq 1 16); do
        shown="$(notice_plugin)" || shown=unread
        [[ $shown == null ]] && break
        expect_poll "the requirement notice of $shown maps" 1 layer_count vgs:notice
        expect_poll "the requirement notice of $shown holds the keyboard" true ipc smoke noticeFocused
        type_keys -k Escape || fail "sending Escape to the requirement notice of $shown failed"
        expect_poll "Escape closes the requirement notice of $shown" closed notice_moved_from "$shown"
      done
      expect_poll "Escape closed every requirement notice" null notice_shown
}

# The pointer on each first-party bar widget the sandbox draws, its tooltip
# open; a widget whose plugin draws no bar item here, for a device or
# program the sandbox lacks, is named and not shot.
widget_centre() { python3 -c 'import json,sys; t=sys.argv[1]; r=json.loads(t) if t.startswith("[") else None; print("%d %d" % (r[0] + r[2] / 2, r[1] + r[3] / 2) if r and r[2] > 0 and r[3] > 0 else "none")' "$1"; }

# tooltip_anchor_box ID: the box of the item whose tooltip tooltip_opened
# reads, the first Tooltip under bar widget ID in readDescendant's order,
# which descendantGeometry shares. A widget with several meters, such as
# vgs.sysmon, opens only the hovered meter's tooltip, and a Tooltip's
# anchor is its parent unless set (shell/Ui/overlay/Tooltip.qml).
tooltip_anchor_box() {
  ipc smoke descendantGeometry "$(bar_key)" "$1" | py_reply 'import json,sys
rows=json.load(sys.stdin)
tip=next((r for r in rows if r["type"] == "Tooltip"), None)
print(json.dumps(rows[tip["parent"]]["box"]) if tip is not None and tip["parent"] >= 0 else "none")'
}

scene_tooltips() { # MODE
  local id at
  warden_status calm warn
  for id in "${tooltip_widgets[@]}"; do
    at="$(widget_centre "$(ipc smoke instanceGeometry "$(bar_key)" "$id")")" || at=none
    if [[ $at == none ]]; then ok "$id draws no bar item in the sandbox"; continue; fi
    hover_widget "the pointer rests on $id" "$id" tooltip_anchor_box || continue
    expect_poll "the $id tooltip opens" true tooltip_opened "$id"
    take_posed "tooltips-$1-${id#vgs.}"
    park_pointer
    expect_poll "the $id tooltip closes" false tooltip_opened "$id"
  done
}
