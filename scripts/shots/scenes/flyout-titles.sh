# Sourced by scripts/sandbox-shots.sh.

scene_flyout-titles_ships() { ships_plugin vgs.sysmon vgs.settings vgs.network vgs.sound vgs.updates; }

scene_flyout-titles_plan() {
  need_setup panels
  scene_use sysmon
}

scene_flyout-titles_launch() { scene_sysmon_launch; }

# Pane.firstLabelInset follows the first item through Columns. For a
# keyed row the title space ends at its label, which can start above
# the row box when the key wraps.
flyout_title_measure() { # MODE HOST ID
  local measured token title
  token="$(ipc smoke themeValue stack.titleSpace)" || { fail "the title token is unreadable"; return; }
  title="$(ipc smoke readDescendant "$2" "$3" Pane title)" || { fail "the $3 title is unreadable"; return; }
  measured="$(ipc smoke descendantGeometry "$2" "$3" | py_reply '
import json,sys
rows=json.load(sys.stdin)
if not isinstance(rows,list):
    print("absent")
    sys.exit(0)
pane=next((i for i,row in enumerate(rows) if row.get("type")=="Pane"),None)
if pane is None:
    print("absent")
    sys.exit(0)
children=[i for i,row in enumerate(rows) if row.get("parent")==pane]
if len(children)<5:
    print("partial")
    sys.exit(0)
block,header,scroll,footer=(children[i] for i in [0,2,3,4])
def within(index,parent):
    at=rows[index].get("parent",-1)
    while at>=0:
        if at==parent: return True
        at=rows[at].get("parent",-1)
    return False
column=next((i for i,row in enumerate(rows) if row.get("type")=="QQuickColumn" and within(i,scroll)),None)
def first_child(parent):
    return next((i for i,row in enumerate(rows) if row.get("parent")==parent and row.get("visible") and row["box"][3]>0),None)
body=first_child(column) if column is not None else None
following=header if rows[header]["box"][3]>0 else footer if body is None else body
if following==body:
    while rows[following]["type"]=="QQuickColumn":
        child=first_child(following)
        if child is None: break
        following=child
    if rows[following].get("name")=="fieldRow":
        label=next((i for i,row in enumerate(rows) if row.get("parent")==following and row.get("name")=="fieldLabel" and row.get("visible") and row["box"][3]>0),None)
        if label is not None: following=label
box=rows[block]["box"]
print(json.dumps({"paneBox":rows[pane]["box"],"titleBlockBox":box,"nextBox":rows[following]["box"],"titleGap":rows[following]["box"][1]-box[1]-box[3]}))
')" || { fail "the $3 title geometry is unreadable"; return; }
  printf 'sandbox-shots: title-geometry source=%s theme=%s id=%s title=%s token=%s value=%s\n' "$capture_source" "$1" "$3" "$title" "$token" "$measured"
  expect "the $3 rendered title gap equals its token" True py_reply 'import json,sys; d=json.load(sys.stdin); print(isinstance(d,dict) and d.get("titleGap") == float(sys.argv[1]) and d.get("titleGap",0)>0)' "$token" <<<"$measured"
}

scene_flyout-titles() { # MODE
  local mode="$1"
  tree_rescan "the System Monitor stand-in is scanned"
  expect "System Monitor enables for its title shot" ok ipc shell setPluginEnabled vgs.sysmon true
  sysmon_shot_settings 7 true true percent false
  sysmon_shot_fixture normal
  expect "System Monitor opens for its title shot" ok ipc smoke invokeInstance "$(bar_key)" vgs.sysmon toggle ''
  expect_poll "System Monitor draws its title" '"System Monitor"' ipc smoke readDescendant panel vgs.sysmon Pane title
  park_pointer
  flyout_title_measure "$mode" panel vgs.sysmon
  take_posed "flyout-titles-$mode-system-monitor-opened"
  expect "System Monitor closes after its title shot" ok ipc shell hide panel vgs.sysmon

  devices_ready title-shot || return 0
  device_reply systemctl 0 $'LoadState=loaded\nActiveState=active' show --property=LoadState --property=ActiveState NetworkManager.service
  device_reply nmcli 0 'org.freedesktop.NetworkManager.network-control:yes' -t -f PERMISSION,VALUE general permissions
  expect "Network enables for its title shot" ok ipc shell setPluginEnabled vgs.network true
  expect "Network refreshes its title-shot replies" ok ipc vgs.network invoke refresh ''
  expect_poll "Network reads its allowed permission" '"allowed"' ipc smoke readInstance service vgs.network access
  expect_poll "Network reads its running service" '"running"' ipc smoke readInstance service vgs.network serviceState
  expect "Network is placed for its title shot" ok ipc shell setPluginPlaced vgs.network true
  expect_poll "Network builds its title-shot widget" True record_exists vgs.network
  click_centre "$(bar_key)" vgs.network || fail "Network did not open from its widget"
  expect_poll "Network draws its title" '"Network"' ipc smoke readDescendant panel vgs.network Pane title
  park_pointer
  flyout_title_measure "$mode" panel vgs.network
  take_posed "flyout-titles-$mode-network-opened"
  expect "Network closes after its title shot" ok ipc shell hide panel vgs.network
  expect "Network disables after its title shot" ok ipc shell setPluginEnabled vgs.network false
  device_reply_clear nmcli
  device_reply_clear systemctl

  devices_audio_play
  expect "Sound enables for its title shot" ok ipc shell setPluginEnabled vgs.sound true
  expect "Sound is placed for its title shot" ok ipc shell setPluginPlaced vgs.sound true
  expect_poll "Sound builds its title-shot widget" True record_exists vgs.sound
  click_centre "$(bar_key)" vgs.sound || fail "Sound did not open from its widget"
  title_sound_stream() { ipc smoke itemTexts panel vgs.sound FormRow | py_reply 'import json,sys; print(str(any("Smoke Player" in text for row in json.load(sys.stdin) for text in row)).lower())'; }
  expect_poll "Sound draws its test stream" true title_sound_stream
  expect_poll "Sound draws its title" '"Sound"' ipc smoke readDescendant panel vgs.sound Pane title
  park_pointer
  flyout_title_measure "$mode" panel vgs.sound
  take_posed "flyout-titles-$mode-sound-opened"
  expect "Sound closes after its title shot" ok ipc shell hide panel vgs.sound
  expect "Sound disables after its title shot" ok ipc shell setPluginEnabled vgs.sound false
  kill -- "-$devices_player_pid" 2>/dev/null || true

  expect "Updates opens its window for its title shot" ok ipc shell summon window vgs.updates '{}'
  expect_poll "Updates draws its title" '"Updates"' ipc smoke readDescendant window vgs.updates Pane title
  park_pointer
  flyout_title_measure "$mode" window vgs.updates
  take_posed "flyout-titles-$mode-updates-opened"
  expect "Updates closes after its title shot" ok ipc shell hide window vgs.updates

  # These controls have both a System page and their own titled flyout.
  # Use each actual panel entry point, including the device stand-ins the
  # preceding title scene readied, rather than judging only its System page.
  local id label
  for id in vgs.mouse vgs.keyboard vgs.displays; do
    case $id in
      vgs.mouse) label=Mouse ;;
      vgs.keyboard) label=Keyboard ;;
      vgs.displays) label=Displays ;;
    esac
    expect "$label enables for its title shot" ok ipc shell setPluginEnabled "$id" true
    expect "$label opens for its title shot" ok ipc shell summon panel "$id" '{}'
    expect_poll "$label draws its title" "\"$label\"" ipc smoke readDescendant panel "$id" Pane title
    park_pointer
    flyout_title_measure "$mode" panel "$id"
    take_posed "flyout-titles-$mode-${id#vgs.}-opened"
    expect "$label closes after its title shot" ok ipc shell hide panel "$id"
    expect "$label disables after its title shot" ok ipc shell setPluginEnabled "$id" false
  done
}
