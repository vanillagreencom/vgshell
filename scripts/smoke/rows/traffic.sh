# Production reader and views over a disposable net-dev file, recorded ss,
# physical interface resolver, and a capture probe seam. No capture or host
# authentication runs. No latency budget: CPU evidence is in the item.
# Polls use expect_poll. A dropped panel release must fail the lease check.
# loads: shell/Hosts/SummonPopup.qml shell/Ui/layout/SurfaceHeight.qml shell/Hosts/PluginSlot.qml -- a startup file the row observes
# loads: scripts/fixtures/traffic/net-dev-after.txt scripts/fixtures/traffic/ss-after.txt scripts/fixtures/traffic/ss-before.txt scripts/smoke/fixtures/traffic/Service.qml scripts/smoke/fixtures/traffic/allow.sh -- a fixture a harness function the row calls starts or reads
set -euo pipefail
expected_errors+=('traffic: kill exit=1 kill: sending signal failed: No such process')
if [[ $repo != "$sandbox/repo" || $shell_tree != "$repo" || $shell_host_path != "$sandbox/host-path" ||
      -e $shim/bandwhich || -L $shim/bandwhich ]]; then
  fail "Traffic needs the sandbox run tree and an unclaimed optional-tool stand-in"
  return 1
fi
traffic_dir="$sandbox/traffic"
mkdir -m 700 -- "$traffic_dir"
cp -- "$home/.config/vgshell/shell.json" "$traffic_dir/shell.json"
traffic_source="$repo/shell/plugins/vgs.traffic"
# loads: shell/plugins/vgs.traffic/Service.qml shell/plugins/vgs.traffic/Panel.qml -- the files the row patches
# loads: scripts/qml_controls.py scripts/qml_source.py -- the source readers past the mutation process
for file in Service.qml Panel.qml; do cp -- "$traffic_source/$file" "$traffic_dir/$file"; done
cp -- "$traffic_source/tui/bandwhich.sh" "$traffic_dir/bandwhich.sh"
cp -- "$repo/scripts/fixtures/traffic/net-dev-before.txt" "$traffic_dir/net-dev"
printf '#!/usr/bin/env bash\nexec python3 %q %q "$@"\n' "$repo/scripts/smoke/fixtures/traffic/ss.py" "$traffic_dir" >"$traffic_dir/ss"
printf '#!/usr/bin/env bash\nfor arg; do case "$arg" in /sys/class/net/enp5s0) echo /sys/devices/pci/net/enp5s0 ;; /sys/class/net/wlan0) echo /sys/devices/pci/net/wlan0 ;; /sys/class/net/*) echo /sys/devices/virtual/net/"${arg##*/}" ;; esac; done\n' >"$traffic_dir/readlink"
# Player's socket belongs to the row's own sleep child, so Details reads a
# real command line. The kill stand-in records its argv and signals
# nothing; it exits 1, as kill(1) does when a signal fails, while
# WORLD/kill-fail exists.
spawn "$traffic_dir/child.log" sleep 600
traffic_child="$spawn_pid"
printf '{"Player": %d}\n' "$traffic_child" >"$traffic_dir/pids"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>%q\nif [[ -e %q ]]; then echo "kill: sending signal failed: No such process" >&2; exit 1; fi\n' "$traffic_dir/kills" "$traffic_dir/kill-fail" >"$traffic_dir/kill"
chmod +x "$traffic_dir/ss" "$traffic_dir/readlink" "$traffic_dir/kill"
traffic_bandwhich_owned=false
traffic_host_bandwhich="$shell_host_path/bandwhich"
traffic_control_module=""
traffic_tui_gate="$traffic_dir/tui-hold"
traffic_tui_identity=""
traffic_release_tui_gate() {
  local identity
  [[ -n $traffic_tui_identity ]] || return 0
  [[ -f $traffic_tui_gate && ! -L $traffic_tui_gate && -O $traffic_tui_gate ]] || return 1
  identity="$(stat -c '%d:%i' -- "$traffic_tui_gate")" || return 1
  [[ $identity == "$traffic_tui_identity" ]] || return 1
  unlink -- "$traffic_tui_gate" || return 1
  traffic_tui_identity=""
}
traffic_install_bandwhich() {
  [[ ! -e $shim/bandwhich && ! -L $shim/bandwhich ]] || return 1
  traffic_bandwhich_owned=true
  install -m 755 -- "$traffic_dir/bandwhich-present" "$shim/bandwhich"
}
traffic_remove_bandwhich() {
  [[ $traffic_bandwhich_owned == true ]] || return 0
  rm -f -- "${shim:?}/bandwhich" || return
  traffic_bandwhich_owned=false
}
traffic_release_control() {
  [[ -n $traffic_control_module ]] || return 0
  release_plugin_control vgs.traffic "$traffic_control_module" || return
  traffic_control_module=""
}
traffic_restore() {
  local file status=0
  traffic_release_tui_gate || status=1
  traffic_release_control || status=1
  # loads: shell/plugins/vgs.traffic/Service.qml shell/plugins/vgs.traffic/Panel.qml -- the files the row restores
  for file in Service.qml Panel.qml; do cp -- "$traffic_dir/$file" "$traffic_source/$file" || status=1; done
  cp -- "$traffic_dir/bandwhich.sh" "$traffic_source/tui/bandwhich.sh" || status=1
  traffic_remove_bandwhich || status=1
  if [[ -L $traffic_dir/host-bandwhich ]]; then
    if [[ -e $traffic_host_bandwhich || -L $traffic_host_bandwhich ]] ||
       ! mv -T -- "$traffic_dir/host-bandwhich" "$traffic_host_bandwhich"; then
      status=1
    fi
  fi
  user_config_restore "$traffic_dir/shell.json" || status=1
  return "$status"
}
smoke_row_abandon=(traffic_restore)
# Hide only the optional tool's link in the sandbox command catalog, so
# the ordinary requirement reader sees the fixture change.
if [[ -L $traffic_host_bandwhich ]]; then
  mv -T -- "$traffic_host_bandwhich" "$traffic_dir/host-bandwhich"
elif [[ -e $traffic_host_bandwhich ]]; then
  fail "Traffic: the sandbox tool catalog did not contain a bandwhich link"
  return 1
fi
printf '#!/usr/bin/env bash\nexit 0\n' >"$traffic_dir/bandwhich-present"
traffic_fixture="$sandbox/tree-traffic-reader-fixture"
mkdir -m 700 -- "$traffic_fixture"
# The command operands resolve beside the sandbox's own running shell,
# including after a behavior control publishes another plugin snapshot.
for file in Service.qml Panel.qml; do
  # loads: shell/plugins/vgs.traffic/Service.qml shell/plugins/vgs.traffic/Panel.qml -- install stages the two shipped files for mutation
  install -D -m 644 -- "$traffic_source/$file" "$traffic_fixture/shell/plugins/vgs.traffic/$file"
done
if ! python3 -B "$repo/scripts/smoke/mutate.py" traffic-reader-fixture "$sandbox"; then
  fail "Traffic: the reader fixture could not be prepared"
  return 1
fi
for file in Service.qml Panel.qml; do
  # loads: shell/plugins/vgs.traffic/Service.qml shell/plugins/vgs.traffic/Panel.qml -- publish the staged versions of those two shipped files
  cp -- "$traffic_fixture/shell/plugins/vgs.traffic/$file" "$traffic_source/$file"
done
# The terminal verifies these bytes before adding the private hold.
cp -- "$repo/scripts/smoke/fixtures/tui/vgs.traffic/tui/bandwhich.sh" "$traffic_source/tui/bandwhich.sh" || return 1
traffic_read() { ipc smoke readInstance service vgs.traffic "$1"; }
traffic_values() { ipc smoke statusValues vgs.traffic; }
traffic_state() { traffic_values | py_reply 'import json,sys;print(json.dumps(json.load(sys.stdin)["traffic"]["state"]))'; }
traffic_panel() { [[ $(ipc smoke instanceGeometry panel vgs.traffic) != absent ]] && echo shown || echo hidden; }
traffic_ss_calls() { if [[ -f $traffic_dir/calls ]]; then wc -l <"$traffic_dir/calls" | tr -d ' '; else echo 0; fi; }
traffic_has_totals() { traffic_values | py_reply 'import json,sys;t=json.load(sys.stdin)["traffic"]; print(isinstance(t["down"],(int,float)) and isinstance(t["up"],(int,float)) and [i["name"] for i in t["interfaces"]]==["enp5s0","wlan0"])'; }
traffic_captured() { traffic_values | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["capture"]["action"]))'; }
# The published capture value's [available, action, has a hint].
traffic_capture_reading() { traffic_values | py_reply 'import json,sys; v=json.load(sys.stdin)["capture"]; print(json.dumps([v.get("available", True), v["action"], bool(v.get("hint"))]))'; }
traffic_capture_hint() { traffic_values | py_reply 'import json,sys; print(json.load(sys.stdin)["capture"].get("hint", ""))'; }
traffic_hint_shown() {
  local hint
  hint="$(traffic_capture_hint)" || return
  ipc smoke readMatchingDescendant panel vgs.traffic Label objectName traffic-capture-hint text |
    py_reply 'import json,sys; print(str(bool(sys.argv[1]) and json.load(sys.stdin)==sys.argv[1]).lower())' "$hint"
}
traffic_close_guidance() {
  ipc smoke readInstance panel vgs.traffic endNote |
    py_reply 'import json,sys; text=json.load(sys.stdin); print(str("which parts" in text and "still running" in text).lower())'
}
traffic_foot() { ipc smoke readInstance panel vgs.traffic footShown; }
traffic_search_focus_contract() { expect_poll "search takes focus on open" true ipc smoke activeFocusWithin panel vgs.traffic TextField; }
traffic_socket_stopped() { python3 - "$traffic_dir" <<'PY'
import pathlib,sys
root=pathlib.Path(sys.argv[1]);p=root/'pid'
if not p.exists(): print('not-started')
else:
    proc=pathlib.Path('/proc')/p.read_text().strip()/'cmdline'
    try: alive=str(root).encode() in proc.read_bytes()
    except FileNotFoundError: alive=False
    print('running' if alive else 'stopped')
PY
}
traffic_snapshot_ready() { traffic_values | py_reply 'import json,sys;t=json.load(sys.stdin)["traffic"]; print(t["state"]=="ready" and {r["name"] for r in t["apps"]}=={"Browser","Player"})'; }
traffic_rows_built() { ipc smoke readInstance panel vgs.traffic rowsBuilt; }
traffic_started_since() { local now; now="$(traffic_read ssStarts)" || return; ((now >= $1)) && echo true || echo false; }
# Two whole samples, each of which hands the rows a new list at every
# status write, leave every row item the panel built in place: the count
# and the ss starts are marked, three more starts mean two samples ended,
# and traffic_rows_kept compares. A control's polls end after 5 s, so the
# wait for samples stays outside a control.
traffic_rows_mark() {
  traffic_mark_built="$(traffic_rows_built)"
  read_count traffic_mark_started "traffic: samples started before" traffic_read ssStarts
  expect_poll "two more samples land" true traffic_started_since "$((traffic_mark_started + 3))"
}
traffic_rows_kept() { # LABEL
  expect "$1" "$traffic_mark_built" traffic_rows_built
}
traffic_popup_reads() { [[ $(ipc smoke popupItemGeometry panel vgs.traffic "" "" "$1" "$2") != absent ]] && echo true || echo false; }
traffic_menu_open() { traffic_popup_reads MenuItem "Close app"; }
traffic_kills() { if [[ -f $traffic_dir/kills ]]; then wc -l <"$traffic_dir/kills" | tr -d ' '; else echo 0; fi; }
traffic_last_kill() { tail -n 1 "$traffic_dir/kills" 2>/dev/null; }
traffic_ending() { traffic_values | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["traffic"]["ending"]))'; }
traffic_inspect_pids() { ipc vgs.traffic invoke inspect "{\"name\":\"$1\"}" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["pids"]))'; }
# Each contract below is a mark, the steps that reach the state, and a
# read, one assertion; a control runs the read alone in its subshell,
# whose polls end after 5 s, after the mark ran outside it.
# The plate under a hovered row is not laid out as a row: FIRST keeps its
# place while the pointer rests on HOVERED and the plate shows.
traffic_hover_mark() { # FIRST HOVERED
  rest_pointer
  traffic_first_box="$(ipc smoke itemGeometry panel vgs.traffic ContentRow "$1")"
  point_item panel vgs.traffic ContentRow "$2" >/dev/null || fail "Traffic row hover failed"
  expect_poll "a hovered row shows the list's plate" true ipc smoke readDescendant panel vgs.traffic ListCursor visible
}
traffic_hover_kept() { expect "a hover moves no row" "$traffic_first_box" ipc smoke itemGeometry panel vgs.traffic ContentRow "$1"; } # FIRST
# A click on ROW opens its actions; once Escape closes them and the panel
# holds the keyboard again, ROW is not highlighted, which it is only while
# the list holds the keyboard.
traffic_click_mark() { # ROW
  click_item panel vgs.traffic ContentRow "$1" || fail "Traffic row click failed"
  expect_poll "a row click opens its actions" true traffic_menu_open
  expect_poll "the row's actions take keyboard focus" '["DismissScope","",false]' ipc smoke popupFocus panel vgs.traffic
  type_keys -k Escape
  expect_poll "Escape closes the row's actions" false traffic_menu_open
  expect_poll "the panel holds the keyboard again" true ipc smoke activeFocusIn panel vgs.traffic
}
traffic_click_kept() { expect "a row click leaves the list without keyboard focus" false ipc smoke readMatchingDescendant panel vgs.traffic ContentRow text "$1" highlighted; } # ROW
traffic_control_open() { # NAME
  publish_plugin_control "traffic-$1" vgs.traffic traffic_control_module || return
  rescan "the $1 control is scanned"
  expect "the $1 control's widget is placed" ok ipc shell setPluginPlaced vgs.traffic true
  expect_poll "the $1 control's widget leases" 1 traffic_read leaseCount
  click_centre "$(bar_key)" vgs.traffic || fail "the $1 control did not open"
  expect_poll "the $1 control publishes per-app traffic" True traffic_snapshot_ready
}
traffic_control_close() { # NAME
  expect "the $1 control closes" ok ipc shell hide panel vgs.traffic
  expect "the $1 control's widget unplaces" ok ipc shell setPluginPlaced vgs.traffic false
  expect_poll "the $1 control releases every lease" 0 traffic_read leaseCount
  traffic_release_control
}
rescan "Traffic's reader fixture is scanned"
expect "Traffic enables" ok ipc shell setPluginEnabled vgs.traffic true
expect "Traffic is placed" ok ipc shell setPluginPlaced vgs.traffic true
expect_poll "Traffic's widget leases totals" 1 traffic_read leaseCount
expect_poll "Traffic publishes physical totals" True traffic_has_totals
expect "a closed panel holds no socket lease" 0 traffic_read socketLeaseCount
expect "a closed panel starts no ss" 0 traffic_ss_calls
: >"$traffic_dir/hold"
click_centre "$(bar_key)" vgs.traffic || fail "Traffic click failed"
expect_poll "a click opens Traffic" shown traffic_panel
traffic_search_focus_contract
expect_poll "the panel acquires its socket lease" 1 traffic_read socketLeaseCount
expect_poll "the first socket sample starts" true traffic_read ssRunning
expect "the first sample shows Measuring" '"measuring"' traffic_state
traffic_started="$(traffic_read ssStarts)"
for _ in 1 2 3; do ipc smoke invokeInstance service vgs.traffic read "" >/dev/null; done
expect "overlapping reads start no second ss" "$traffic_started" traffic_read ssStarts
expect_poll "one socket child is live" running traffic_socket_stopped
expect "ss receives the specified connected TCP request" '["-tinpeH", "state", "connected"]' head -1 "$traffic_dir/calls"
rm -- "${traffic_dir:?}/hold"
expect_poll "the reader publishes per-app traffic" True traffic_snapshot_ready
expect "a needed capture probe offers Allow" true traffic_captured
expect "bandwhich is absent in the stock fixture" false traffic_foot
expect "KB/s shows no decimals by default" "34 KB/s" ipc smoke invokeInstanceArgs panel vgs.traffic rate '{"args":[34816]}'
expect "MB/s shows one decimal by default" "12.2 MB/s" ipc smoke invokeInstanceArgs panel vgs.traffic rate '{"args":[12792627]}'
traffic_rows_mark
traffic_rows_kept "samples change the rows in place"
traffic_built="$(traffic_rows_built)"
click_item panel vgs.traffic Button Upload || fail "Traffic upload header click failed"
expect_poll "a pointer sorts by upload" '"up"' ipc smoke readInstance panel vgs.traffic sortKey
expect "upload starts in descending order" false ipc smoke readInstance panel vgs.traffic ascending
type_keys -k Return
expect_poll "Return reverses the focused header" true ipc smoke readInstance panel vgs.traffic ascending
expect "a sort moves the rows it built" "$traffic_built" traffic_rows_built
# Ascending upload puts Player first.
traffic_hover_mark Player Browser
traffic_hover_kept Player
traffic_click_mark Browser
expect "a row click selects its app" '"app:Browser"' ipc smoke readInstance panel vgs.traffic currentKey
traffic_click_kept Browser
click_item panel vgs.traffic ContentRow Player || fail "Traffic Details row click failed"
expect_poll "the Details row's actions open" true traffic_menu_open
click_item popup:panel vgs.traffic "" "" MenuItem Details || fail "Traffic Details click failed"
expect_poll "Details shows the app's command line" true traffic_popup_reads DisplayedText "sleep 600"
expect "Details shows the app's pid" true traffic_popup_reads DisplayedText "$traffic_child"
expect "Details shows the app's peer" true traffic_popup_reads DisplayedText "198.51.100.1:443"
expect "Details shows the connection's state" true traffic_popup_reads DisplayedText "Open"
type_keys -k Escape
expect_poll "Escape closes Details" false traffic_popup_reads DisplayedText "sleep 600"
expect "the service names the row's own pid" "[$traffic_child]" traffic_inspect_pids Player
expect "a kill of a pid outside the row is refused" "refused: kill=changed" ipc vgs.traffic invoke kill '{"name":"Player","pids":[42]}'
expect "a refused kill runs no kill" 0 traffic_kills
click_item panel vgs.traffic ContentRow Player || fail "Traffic Close app row click failed"
expect_poll "the Close app row's actions open" true traffic_menu_open
click_item popup:panel vgs.traffic "" "" MenuItem "Close app" || fail "Traffic Close app click failed"
expect_poll "Close app asks first, naming the app" true traffic_popup_reads DisplayedText "Close Player?"
expect "the question names the pid" true traffic_popup_reads DisplayedText "Process $traffic_child"
expect "nothing is signalled before the answer" 0 traffic_kills
click_item popup:panel vgs.traffic "" "" Button "Close app" || fail "Traffic Close app answer failed"
expect_poll "Close app sends SIGTERM to the row's process" "-TERM $traffic_child" traffic_last_kill
expect_poll "the panel learns the request was sent" '{"name": "Player", "state": "sent"}' traffic_ending
# The question opens with Cancel focused: Return cancels, and Tab then
# Return presses Close app.
click_item panel vgs.traffic ContentRow Player || fail "Traffic cancelled Close app row click failed"
expect_poll "the cancelled Close app row's actions open" true traffic_menu_open
click_item popup:panel vgs.traffic "" "" MenuItem "Close app" || fail "Traffic cancelled Close app click failed"
expect_poll "the cancelled Close app asks first" true traffic_popup_reads DisplayedText "Close Player?"
type_keys -k Return
expect_poll "Return presses the focused Cancel" false traffic_popup_reads DisplayedText "Close Player?"
expect "a cancelled Close app runs no kill" 1 traffic_kills
: >"$traffic_dir/kill-fail"
click_item panel vgs.traffic ContentRow Player || fail "Traffic failing Close app row click failed"
expect_poll "the failing Close app row's actions open" true traffic_menu_open
click_item popup:panel vgs.traffic "" "" MenuItem "Close app" || fail "Traffic failing Close app click failed"
expect_poll "the failing Close app asks first" true traffic_popup_reads DisplayedText "Close Player?"
type_keys -k Tab -k Return
expect_poll "Tab and Return press Close app" 2 traffic_kills
expect_poll "a failed kill reaches the panel" '{"name": "Player", "state": "failed"}' traffic_ending
expect_poll "the panel asks to check what is still running after a failed close" true traffic_close_guidance
rm -- "${traffic_dir:?}/kill-fail"
kill "$traffic_child" 2>/dev/null || true
wait "$traffic_child" 2>/dev/null || true
click_item panel vgs.traffic TextField "" || fail "Traffic search focus failed"
expect_poll "a click focuses search" true ipc smoke activeFocusWithin panel vgs.traffic TextField
type_keys 'zzzz' || fail "Traffic search input failed"
expect_poll "search filters named apps" true ipc smoke readInstance panel vgs.traffic emptyShown
type_keys -k Escape
expect_poll "Escape clears the search" '""' ipc smoke readDescendant panel vgs.traffic TextField text
expect "the cleared search keeps its panel" shown traffic_panel
type_keys -k Escape
expect_poll "the second Escape closes the panel" hidden traffic_panel
expect_poll "closing releases ss" 0 traffic_read socketLeaseCount
expect_poll "the socket child ends" stopped traffic_socket_stopped
# The bar host is passive. A disposable popup gives the production Widget
# a keyboard seat and focuses its production BarItem before a real Return.
mkdir -p -- "$traffic_dir/keyboard"
python3 - "$traffic_dir/keyboard/Keyboard.qml" "$traffic_source" <<'PY'
import pathlib,sys
pathlib.Path(sys.argv[1]).write_text('''import QtQuick
import Quickshell
import "file://'''+sys.argv[2]+'''" as Traffic
PopupWindow {
    id: win
    property var reader
    required property var original
    anchor.item: original
    grabFocus: true
    visible: true
    implicitWidth: widget.implicitWidth
    implicitHeight: widget.implicitHeight
    readonly property bool focused: widget.children.some(child => child.activeFocus)
    readonly property bool rateCaseCorrect: {
        const rates = reader.displayedTextItems(widget).filter(item => item.role === "bar" && reader.displayedText(item).indexOf("/s") >= 0);
        return rates.length === 2 && rates.every(owner => {
            const renderer = reader.displayedTextRenderer(owner);
            return renderer !== null && renderer.font.capitalization === Font.MixedCase;
        });
    }
    Traffic.Widget {
        id: widget
        shell: win.original.shell
        bar: win.original.bar
        settings: win.original.settings
        Component.onCompleted: Qt.callLater(() => {
            const button = widget.children.find(child => child.label === "Network Traffic" && child.visible);
            if (button) button.forceActiveFocus(Qt.TabFocusReason);
        })
    }
}
''')
PY
expect "the production widget builds in a keyboard popup" ok ipc smoke popupLoad traffic-keyboard "$traffic_dir/keyboard/Keyboard.qml" "$(bar_key)" vgs.traffic '{"original":"@instance","reader":"@reader"}'
expect_poll "the production BarItem holds focus" true ipc smoke popupRead traffic-keyboard focused
expect_poll "both rendered bar rates keep the lowercase s" true ipc smoke popupRead traffic-keyboard rateCaseCorrect
type_keys -k Return
expect_poll "Return on the focused widget opens Traffic" shown traffic_panel
rest_pointer
click 10 "$((mon_h - 10))" || fail "Traffic outside click failed"
expect_poll "a click outside closes Traffic" hidden traffic_panel
expect_poll "outside dismissal releases ss" 0 traffic_read socketLeaseCount
expect "the keyboard popup is released" ok ipc smoke popupDrop traffic-keyboard
# The requirement catalog sees the row-owned tool. The capture fixture
# supplies the reported step, while the terminal records the real action.
traffic_install_bandwhich
rescan "Traffic sees the optional tool"
expect_poll "Traffic's widget reacquires after scan" 1 traffic_read leaseCount
click_centre "$(bar_key)" vgs.traffic || fail "Traffic present-tool click failed"
expect "the needed capture seam publishes" ok ipc vgs.traffic invoke capture-fixture '{"state":"needed","reason":"capture-needed"}'
expect_poll "the installed optional tool shows the foot" true traffic_foot
expect_poll "the foot offers Allow" true traffic_captured
terminal_stand_in
terminal_ready Traffic
hold_runs
forget_record
expect "Allow uses the declared core system action" ok ipc smoke invokeInstance panel vgs.traffic seeAll ""
expect_poll "Allow opens the core system step in a visible terminal" "$(core_words core/system 'System setup' org.vgs.tui system apply bandwhich-capture)" recorded
release_runs
expect_run_end "the capture terminal stand-in ends" core/system
expect "the ready capture seam publishes" ok ipc vgs.traffic invoke capture-fixture '{"state":"ready","reason":"granted"}'
expect_poll "ready removes Allow" false traffic_captured
# An absent step reads by the requirement Service.qml passes: bandwhich
# found outside the trusted folders reads Not available with its why, and
# a missing bandwhich names the install action, with another hint. The
# row pins no wording.
expect "the absent capture seam with bandwhich found publishes" ok ipc vgs.traffic invoke capture-fixture '{"state":"absent","reason":"bandwhich-missing"}'
expect_poll "bandwhich outside the trusted folders reads Not available with a hint" '[false, false, true]' traffic_capture_reading
expect_poll "the panel shows the outside-copy hint" true traffic_hint_shown
expect "the untrusted capture seam publishes" ok ipc vgs.traffic invoke capture-fixture '{"state":"denied","reason":"install-untrusted"}'
expect_poll "the panel shows the untrusted-copy hint" true traffic_hint_shown
expect "the untrusted-copy hint is visible" true ipc smoke readMatchingDescendant panel vgs.traffic Label objectName traffic-capture-hint visible
expect "the See all button is disabled" false ipc smoke readMatchingDescendant panel vgs.traffic Button text "See all network traffic" enabled
expect "the untrusted copy offers no permission" false traffic_captured
expect "the absent capture seam publishes again" ok ipc vgs.traffic invoke capture-fixture '{"state":"absent","reason":"bandwhich-missing"}'
expect_poll "the outside-copy reading returns" true traffic_hint_shown
traffic_found_hint="$(traffic_capture_hint)"
traffic_remove_bandwhich
rescan "Traffic sees the optional tool removed"
expect_poll "the service finds no optional tool" false traffic_read bandwhichPresent
expect "the absent capture seam with bandwhich missing publishes" ok ipc vgs.traffic invoke capture-fixture '{"state":"absent","reason":"bandwhich-missing"}'
expect_poll "a missing bandwhich names the install action with a hint" '[true, "tools", true]' traffic_capture_reading
if [[ $(traffic_capture_hint) != "$traffic_found_hint" ]]; then ok "the two absent readings give different hints"; else fail "the two absent readings give the same hint"; fi
traffic_install_bandwhich
rescan "Traffic sees the optional tool return"
expect_poll "the service finds the optional tool again" true traffic_read bandwhichPresent
expect "the ready capture seam publishes again" ok ipc vgs.traffic invoke capture-fixture '{"state":"ready","reason":"granted"}'
expect_poll "ready again removes Allow" false traffic_captured
click_centre "$(bar_key)" vgs.traffic || fail "Traffic ready-tool click failed"
expect_poll "Traffic opens again after the capture terminal" shown traffic_panel
if ! (set -o noclobber; : >"$traffic_tui_gate"); then
  fail "Traffic cannot acquire the private terminal hold"
  return 1
fi
traffic_tui_identity="$(stat -c '%d:%i' -- "$traffic_tui_gate")" || return 1
forget_record
expect "See all launches the plugin's safe TUI fixture" ok ipc smoke invokeInstance panel vgs.traffic seeAll ""
expect_poll "See all selects its declared TUI" "$(words vgs.traffic/bandwhich tui/bandwhich.sh)" recorded_tail
traffic_tui_window() { hypr -j clients | py_reply 'import json,sys; print(sum(c["class"]=="org.vgs.tui.wide" for c in json.load(sys.stdin)))'; }
traffic_active_class() { hypr -j activewindow | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("class")))'; }
expect_poll "See all opens one terminal" 1 traffic_tui_window
expect_poll "the launcher ends while its terminal stays open" '[]' lent tui.launching
expect "Traffic remains available for launch-or-focus" ok ipc shell summon panel vgs.traffic '{}'
spawn_display "$traffic_dir/other.log" "${shell_env[@]}" -- "$sandbox/toplevel" org.example.traffic Traffic-other
traffic_other_pid="$spawn_pid"
expect_poll "another client takes focus" '"org.example.traffic"' traffic_active_class
expect "a second See all finds the live key" "refused: tui=bandwhich reason=busy" ipc smoke invokeInstance panel vgs.traffic seeAll ""
expect_poll "the second See all focuses its terminal" '"org.vgs.tui.wide"' traffic_active_class
expect "the second See all starts no second terminal" 1 traffic_tui_window
kill "$traffic_other_pid" 2>/dev/null || true
wait "$traffic_other_pid" 2>/dev/null || true
traffic_release_tui_gate || return 1
expect_run_end "the all-traffic terminal ends" vgs.traffic/bandwhich
expect "Traffic closes after its footer cases" ok ipc shell hide panel vgs.traffic
traffic_widget_box="$(ipc smoke instanceGeometry "$(bar_key)" vgs.traffic)"
read -r traffic_x traffic_y < <(python3 -c 'import json,sys;x,y,w,h=json.loads(sys.argv[1]);print(int(x+w/2),int(y+h/2))' "$traffic_widget_box")
hover "$((traffic_x - 1))" "$traffic_y" && right_click "$traffic_x" "$traffic_y" || fail "Traffic right click failed"
expect_poll "right click keeps the shared widget menu" true ipc smoke readInstance "$(bar_key)" vgs.traffic frameMenuOpen
expect "Traffic keeps Hide, Readme and Settings" '["Hide","Readme","Settings"]' ipc smoke readInstance "$(bar_key)" vgs.traffic frameMenuEntries
type_keys -k Down -k Return
expect_poll "Hide opens the confirmation" true ipc smoke readInstance "$(bar_key)" vgs.traffic frameDialogOpen
type_keys -k Tab -k Return
expect_poll "no widget or panel leaves a lease" 0 traffic_read leaseCount
expect_poll "no lease leaves a running timer" false traffic_read timerRunning
expect_poll "no lease leaves ss running" false traffic_read ssRunning
# A disposable panel that feeds its rows a plain list must fail the same
# in-place assertion: the Repeater then rebuilds every row at each status
# write. The control's log keeps the count it built.
publish_plugin_control traffic-plain-list vgs.traffic traffic_control_module ||
  { fail "could not publish the traffic-plain-list control"; return 1; }
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.traffic at ')
rescan "the plain-list rows control is scanned"
expect "the rows control's widget is placed" ok ipc shell setPluginPlaced vgs.traffic true
expect_poll "the rows control's widget leases" 1 traffic_read leaseCount
click_centre "$(bar_key)" vgs.traffic || fail "the rows control did not open"
expect_poll "the rows control publishes per-app traffic" True traffic_snapshot_ready
traffic_rows_mark
traffic_rows_control() { (failures=0 behaviour_failures=0; traffic_rows_kept "the control's rows" >"$traffic_dir/rows-control.log"; echo "$failures"); }
expect "a plain list breaks the in-place test" 1 traffic_rows_control
printf '  control log: rows built %s -> %s while ss started %s -> %s\n' "$traffic_mark_built" "$(traffic_rows_built)" "$traffic_mark_started" "$(traffic_read ssStarts)"
expect "the rows control closes" ok ipc shell hide panel vgs.traffic
expect "the rows control's widget unplaces" ok ipc shell setPluginPlaced vgs.traffic false
expect_poll "the rows control releases every lease" 0 traffic_read leaseCount
traffic_release_control
# A disposable panel whose cursor sits in the rows' Column must fail the
# hover read: the shown plate is laid out as the first row.
traffic_control_open "cursor-in-column" || { fail "the cursor control could not be prepared"; return 1; }
traffic_hover_mark Player Browser
traffic_hover_control() { (failures=0 behaviour_failures=0; traffic_hover_kept Player >"$traffic_dir/hover-control.log"; echo "$failures"); }
expect "a cursor in the rows' Column breaks the hover test" 1 traffic_hover_control
sed 's/^ */  control log: /' "$traffic_dir/hover-control.log"
rest_pointer
traffic_control_close "cursor-in-column"
# A disposable panel whose row click takes the keyboard, as before, must
# fail the click read.
traffic_control_open "click-focus" || { fail "the click-focus control could not be prepared"; return 1; }
traffic_click_mark Browser
traffic_click_control() { (failures=0 behaviour_failures=0; traffic_click_kept Browser >"$traffic_dir/click-control.log"; echo "$failures"); }
expect "a click that takes the keyboard breaks the click test" 1 traffic_click_control
sed 's/^ */  control log: /' "$traffic_dir/click-control.log"
traffic_control_close "click-focus"
# A disposable panel with the wrong initial target must fail the same
# search-focus assertion used before any click in the first open.
publish_plugin_control traffic-wrong-initial-focus vgs.traffic traffic_control_module ||
  { fail "could not publish the traffic-wrong-initial-focus control"; return 1; }
rescan "the wrong initial focus control is scanned"
expect "the focus control's widget is placed" ok ipc shell setPluginPlaced vgs.traffic true
expect_poll "the focus control's widget leases" 1 traffic_read leaseCount
click_centre "$(bar_key)" vgs.traffic || fail "the focus control did not open"
expect_poll "the focus control opens Traffic" shown traffic_panel
expect_poll "the focus control leaves search unfocused" false ipc smoke activeFocusWithin panel vgs.traffic TextField
traffic_focus_control() { (failures=0 behaviour_failures=0; traffic_search_focus_contract >"$traffic_dir/focus-control.log"; echo "$failures"); }
expect "the wrong initial target breaks the focus test" 1 traffic_focus_control
expect "the focus control closes" ok ipc shell hide panel vgs.traffic
expect "the focus control's widget unplaces" ok ipc shell setPluginPlaced vgs.traffic false
expect_poll "the focus control releases every lease" 0 traffic_read leaseCount
traffic_release_control
# A disposable production panel copy omits its close release. Its reading
# must report a surviving lease after Escape and widget unplacement.
publish_plugin_control traffic-dropped-panel-release vgs.traffic traffic_control_module ||
  { fail "could not publish the traffic-dropped-panel-release control"; return 1; }
rescan "the dropped panel release control is scanned"
expect "the release control's widget is placed" ok ipc shell setPluginPlaced vgs.traffic true
expect_poll "the release control's widget leases" 1 traffic_read leaseCount
click_centre "$(bar_key)" vgs.traffic || fail "the release control did not open"
expect_poll "the release control's panel leases" 1 traffic_read socketLeaseCount
expect "the release control closes" ok ipc shell hide panel vgs.traffic
expect "the release control's widget unplaces" ok ipc shell setPluginPlaced vgs.traffic false
expect_poll "the control leaves its dropped panel lease" 1 traffic_read leaseCount
traffic_dropped_release_control() { (failures=0 behaviour_failures=0; expect "the panel must release its lease" 0 traffic_read leaseCount >"$traffic_dir/release-control.log"; echo "$failures"); }
expect "a dropped release breaks the lease test" 1 traffic_dropped_release_control
expect "Traffic disables after its row" ok ipc shell setPluginEnabled vgs.traffic false
expect_poll "the service is destroyed" False record_exists vgs.traffic
traffic_restore
smoke_row_abandon=()
rescan "Traffic restores its files and configuration"
rest_pointer
