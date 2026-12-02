# Sourced by scripts/sandbox-shots.sh.

scene_notice-banners_ships() {
  ships_plugin vgs.settings vgs.system vgs.packages vgs.network vgs.vpn vgs.tailscale vgs.bluetooth vgs.updates &&
    { ships_plugin vgs.glass || ships_plugin vgs.windows; }
}

# The archived notice lived on Windows. The live Glass pane owns it now.
notice_banner_glass_pane() {
  if ships_plugin vgs.glass; then echo vgs.glass; else echo vgs.windows; fi
}

scene_notice-banners_setup() {
      # Plant refused results in the disposable product tree. The real
      # callers, their containers and their routing remain the renderer.
      python3 - "$repo" "$(notice_banner_glass_pane)" <<'PYBANNERS'
from pathlib import Path
import sys
root = Path(sys.argv[1])
def edit(name, old, new):
    path = root / name
    assert not path.is_symlink()
    source = path.read_text()
    assert source.count(old) == 1, (name, old, source.count(old))
    path.write_text(source.replace(old, new))
def method(plugin, entry, code):
    edit(f"shell/plugins/{plugin}/{entry}.qml", "    id: root\n", "    id: root\n" + code + "\n")
method("vgs.settings", "Window", '''
    property var bannerShotHeads: []
    property string bannerShotText: ""
    function bannerShot(state) {
        bannerShotHeads = [];
        if (state === "list") { showList(Qt.OtherFocusReason); notice = "No plugin named Calendar is available."; }
        else {
            openPlugin("vgs.launcher", Qt.OtherFocusReason, "Settings");
            if (state === "problems") {
                detail.row = Object.assign({}, detail.row, { errors: ["hyprland: SUPER+COMMA for vgs.launcher:toggle skipped: already bound by vgs.settings"] });
                bannerShotText = Reply.line(detail.row.errors[0], plugins, ShortcutLabels.shortcutText);
            }
            if (state === "refusals") bannerShotHeads = ["Could not save this change. Try again.", "Could not open the tool install notice.", "Could not retry the setup step."];
        }
        return state;
    }''')
edit("shell/plugins/vgs.settings/Window.qml", "    function headReplies(id) {", "    function headReplies(id) {\n        if (bannerShotHeads.length) return bannerShotHeads;")
for plugin in ("vgs.packages", "vgs.system"):
    method(plugin, "Pane" if plugin == "vgs.packages" else "Window", '    function bannerShot(state) { ' + ('problem' if plugin == "vgs.packages" else 'notice') + ' = state; return state; }')
for plugin in ("vgs.network", "vgs.tailscale"):
    method(plugin, "Pane", '    function bannerShot(state) { body.localProblem = state; return state; }')
method("vgs.bluetooth", "Panel", '    function bannerShot(state) { power.shell = null; power.problem = state; return state; }')
method("vgs.tailscale", "Panel", '''
    function bannerShot(state) {
        if (state === "exit") { choosing = true; chooser.problem = "This exit node is offline."; }
        else { choosing = false; body.localProblem = "Could not connect. Try again."; }
        return state;
    }''')
method("vgs.vpn", "Pane", '    function bannerShot(state) { return body.bannerShot(state); }')
method("vgs.vpn", "VpnBody", '''
    function bannerShot(state) {
        localProblem = state === "problem" ? "Could not connect. Try again." : "";
        nordSection.bannerShotProblem = state === "problem" ? "" : "Could not load NordVPN locations. Try again.";
        nordSection.opened = state === "nord-dialog";
        if (nordSection.opened) Qt.callLater(nordSection.revealPicker);
        return state;
    }''')
edit("shell/plugins/vgs.vpn/VpnBody.qml", '            visible: root.expanded && root.listed\n            shell: root.shell\n            requestProblem:', '            visible: root.expanded\n            shell: root.shell\n            requestProblem:')
edit("shell/plugins/vgs.vpn/NordSection.qml", '    readonly property string problem: opened && requestProblem !== "" ? requestProblem : state.problem || ""', '    property string bannerShotProblem: ""\n    readonly property string problem: bannerShotProblem || (opened && requestProblem !== "" ? requestProblem : state.problem || "")')
method("vgs.updates", "Window", '''
    property var bannerShotOutcome: null
    function bannerShot(state) { bannerShotOutcome = { ended: state, text: state === "stopped" ? "The update run was stopped." : "The update run failed. Open the last log for details." }; return state; }''')
edit("shell/plugins/vgs.updates/Window.qml", "readonly property var outcome: values.lastRun ?? null", "readonly property var outcome: bannerShotOutcome ?? values.lastRun ?? null")
edit("shell/plugins/vgs.updates/Window.qml", "        refresh();", "")
edit(f"shell/plugins/{sys.argv[2]}/Pane.qml", '    readonly property string layerGlassProblem: layerGlass === null ? "" : layerGlass.operation.reason !== ""\n        ? layerGlass.operation.reason : ["eligible", "not-loaded", "checking"].indexOf(layerGlass.observed.kind) === -1\n            ? layerGlass.observed.reason : ""', '    readonly property string layerGlassProblem: "VGlass could not load. Try rebuilding it."')
PYBANNERS
      tree_rescan "the notice banner capture states are scanned"
      for id in vgs.settings vgs.system; do expect "the banner capture enables $id" ok ipc shell setPluginEnabled "$id" true; done
      close_notices
}

# The page notices and the carried Callout callers, each in the real page
# with a refused result planted by notice-banners' disposable setup.
notice_banner_read() { # HOST ID TYPE KEY VALUE PROPERTY
  ipc smoke readMatchingDescendant "$@"
}

notice_banner_type() { # FILE OBJECT_NAME OLD_TYPE
  python3 - "$tree/$1" "$2" "$3" <<'PYTYPE'
import re, sys
from pathlib import Path
source = Path(sys.argv[1]).read_text()
print("Callout" if re.search(r'Callout\s*\{\s*objectName:\s*"' + re.escape(sys.argv[2]) + '"', source) else sys.argv[3])
PYTYPE
}

notice_banner_take() { # MODE NAME HOST ID TYPE TEXT
  local mode="$1" name="$2" host="$3" id="$4" type="$5" text="$6"
  expect_poll "the $name message is visible" true notice_banner_read "$host" "$id" "$type" text "$text" visible
  park_pointer
  take "notice-banners-$mode-$name"
}

scene_notice-banners() { # MODE
  local mode="$1" state type=Label glass_pane
  glass_pane="$(notice_banner_glass_pane)"
  expect "Plugins opens for its notices" ok ipc shell summon window vgs.settings '{}'
  expect_poll "Plugins maps for its notices" 1 settings_count
  for state in problems refusals list; do
    expect "Plugins plants its $state state" "$state" ipc smoke invokeInstance window vgs.settings bannerShot "$state"
    case $state in
      problems) type=LinkText; tree_has shell/plugins/vgs.settings/PluginPage.qml 'tone: Steps.problemTone([modelData])' && type=Callout
        local problem_text
        problem_text="$(ipc smoke readInstance window vgs.settings bannerShotText | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return 1
        notice_banner_take "$mode" plugin-problem window vgs.settings "$type" "$problem_text" ;;
      refusals) type=Label; tree_has shell/plugins/vgs.settings/PluginPage.qml 'model: page.row === null ? [] : page.panel.headReplies(page.row.id)' && type=Callout
        local refusals=$'Could not save this change. Try again.\nCould not open the tool install notice.\nCould not retry the setup step.'
        [[ $type != Callout ]] || refusals='Could not save this change. Try again.'
        notice_banner_take "$mode" plugin-refusals window vgs.settings "$type" "$refusals" ;;
      list) type=Label; tree_has shell/plugins/vgs.settings/ListPage.qml 'objectName: "plugins-notice"' && type=Callout
        notice_banner_take "$mode" plugin-list window vgs.settings "$type" 'No plugin named Calendar is available.' ;;
    esac
  done
  settings_close
  expect "Voice is off for its setup notice" ok ipc shell setPluginEnabled vgs.voice false
  expect "Plugins opens the disabled Voice setup" ok ipc shell summon window vgs.settings '{"plugin":"vgs.voice","tab":"Setup"}'
  expect_poll "Plugins maps the disabled setup page" 1 settings_count
  page_setup
  expect_poll "the disabled setup notice is visible" true notice_banner_read window vgs.settings Callout title 'Turn on Voice to continue setup' visible
  take "notice-banners-$mode-disabled-setup"
  settings_close
  expect "System opens for its page notice" ok ipc shell summon window vgs.system '{}'
  expect "System plants its page notice" 'That section is not available.' ipc smoke invokeInstance window vgs.system bannerShot 'That section is not available.'
  type=Label; tree_has shell/plugins/vgs.system/Window.qml 'objectName: "system-notice"' && type=Callout
  notice_banner_take "$mode" system window vgs.system "$type" 'That section is not available.'
  expect "System closes its page notice" ok ipc shell hide window vgs.system
  local plugin message
  for plugin in packages network vpn tailscale; do
    expect "$plugin enables for its notice" ok ipc shell setPluginEnabled "vgs.$plugin" true
    close_notices
    expect "System opens $plugin for its notice" ok ipc shell summon window vgs.system "{\"pane\":\"vgs.$plugin\"}"
    expect_poll "System mounts $plugin for its notice" "[\"vgs.$plugin\"]" window_panes
    message='Could not connect. Try again.'
    [[ $plugin != packages ]] || message='Could not save this change. Try again.'
    if [[ $plugin == vpn ]]; then state=problem; else state="$message"; fi
    expect "$plugin plants its refused result" "$state" ipc smoke invokeInstance window "vgs.$plugin" bannerShot "$state"
    type=Label
    case $plugin in
      packages) tree_has shell/plugins/vgs.packages/Pane.qml 'objectName: "packages-problem"' && type=Callout ;;
      network) type="$(notice_banner_type shell/plugins/vgs.network/NetworkBody.qml network-problem LinkText)" || return 1 ;;
      vpn) type="$(notice_banner_type shell/plugins/vgs.vpn/VpnBody.qml vpn-problem Label)" || return 1 ;;
      tailscale) type="$(notice_banner_type shell/plugins/vgs.tailscale/TailscaleBody.qml tailscale-problem Label)" || return 1 ;;
    esac
    notice_banner_take "$mode" "$plugin" window "vgs.$plugin" "$type" "$message"
    if [[ $plugin == vpn ]]; then
      expect "Nord plants its section error" nord-section ipc smoke invokeInstance window vgs.vpn bannerShot nord-section
      ipc smoke revealText window vgs.system RowAction 'Change location' >/dev/null || fail "Nord's location action is not drawn"
      notice_banner_take "$mode" nord-section window vgs.vpn Callout 'Could not load NordVPN locations. Try again.'
      expect "Nord opens its location dialog with the error" nord-dialog ipc smoke invokeInstance window vgs.vpn bannerShot nord-dialog
      expect_poll "Nord's location dialog is visible" true notice_banner_read window vgs.vpn Dialog objectName vpn-nord-picker visible
      park_pointer
      take "notice-banners-$mode-nord-dialog"
    fi
    expect "System closes $plugin after its notice" ok ipc shell hide window vgs.system
  done
  expect "Tailscale opens its exit chooser for its notice" ok ipc shell summon panel vgs.tailscale '{}'
  expect "Tailscale plants the offline exit result" exit ipc smoke invokeInstance panel vgs.tailscale bannerShot exit
  type="$(notice_banner_type shell/plugins/vgs.tailscale/ExitNodes.qml tailscale-exit-problem Label)" || return 1
  notice_banner_take "$mode" tailscale-exit panel vgs.tailscale "$type" 'This exit node is offline.'
  expect "Tailscale closes its exit chooser" ok ipc shell hide panel vgs.tailscale
  expect "Bluetooth enables for its error notice" ok ipc shell setPluginEnabled vgs.bluetooth true
  close_notices
  expect "Bluetooth opens its power error notice" ok ipc shell summon panel vgs.bluetooth '{}'
  expect "Bluetooth plants its refused power result" 'VGS could not turn Bluetooth on.' ipc smoke invokeInstance panel vgs.bluetooth bannerShot 'VGS could not turn Bluetooth on.'
  # The old caller displays its hint ahead of an error. The fixture keeps
  # the error visible in the before image by supplying no competing hint.
  type=Label; tree_has shell/plugins/vgs.bluetooth/Panel.qml 'objectName: "bluetooth-power-problem"' && type=Callout
  notice_banner_take "$mode" bluetooth panel vgs.bluetooth "$type" 'VGS could not turn Bluetooth on.'
  expect "Bluetooth closes its power error notice" ok ipc shell hide panel vgs.bluetooth
  updates_snapshot_plant
  expect "Updates enables for its outcome notice" ok ipc shell setPluginEnabled vgs.updates true
  close_notices
  expect "Updates opens for its outcome notice" ok ipc shell summon window vgs.updates '{}'
  for state in failed stopped; do
    expect "Updates plants its $state result" "$state" ipc smoke invokeInstance window vgs.updates bannerShot "$state"
    if [[ $state == failed ]]; then message='The update run failed. Open the last log for details.'; else message='The update run was stopped.'; fi
    notice_banner_take "$mode" "updates-$state" window vgs.updates Callout "$message"
  done
  expect "Updates closes after its outcome notices" ok ipc shell hide window vgs.updates
  expect "$glass_pane enables for its layer glass notice" ok ipc shell setPluginEnabled "$glass_pane" true
  close_notices
  expect "System opens $glass_pane for its layer glass notice" ok ipc shell summon window vgs.system "{\"pane\":\"$glass_pane\"}"
  expect_poll "System mounts $glass_pane for its layer glass notice" "[\"$glass_pane\"]" window_panes
  ipc smoke revealText window vgs.system Callout 'VGlass could not load. Try rebuilding it.' >/dev/null || fail "the VGlass notice is not drawn"
  notice_banner_take "$mode" "${glass_pane#vgs.}" window "$glass_pane" Callout 'VGlass could not load. Try rebuilding it.'
  expect "System closes after the layer glass notice" ok ipc shell hide window vgs.system
}
