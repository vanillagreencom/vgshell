# Open split readings (VGS-2674): each place a surface opens is opened on a
# fresh shell of a harness copy that scripts/smoke/open-split.py stamps,
# three times, its first open and two reopens, each after the surface
# before it was destroyed. Each open's reading splits component load,
# object creation, the instance's lending row, the shell-tool attachment
# with every binding it runs, the rest of the build, the plugin's own
# open(), the host's synchronous handler and the first frame Qt queued for
# the opened window, as separate figures. The row prints them,
# `open-split: place=... part=build|open ...`, and writes each reading to
# open-split/<place>-<open>.json under the run's log directory, with the
# world's CPU pressure over that open's window beside it.
# The places, each on its own shell except Jarvis Chat and the Settings
# Voice page, which share one Jarvis fixture shell: Jarvis Chat, opened
# first, and the Settings Voice page its Voice settings link opens under a
# speech-only (duplex) voice; the VPN panel; System opened on Displays;
# the VPN, Power and Displays panes selected in an open System window
# opened on another of them; Add Widget; the Themes panel; and the Theme
# browser's initial view, whose figure is its open() span. The device fakes device-fakes.sh leaves stand
# under VPN, Power and Displays; the nested output draws at 1x. Each
# shell of the harness copy opens nothing until the Themes service holds
# its catalog answer, which its views draw.
# Tailscale takes its first-open ceilings with its first status reply held
# in the device stand-in and flyout motion off for this scenario alone.
# Its first paired frame must draw the named container and pending
# indicator; after release it must draw the connected state. The control
# copy reveals the spinner after that swap, while the reply is still held.
# The recorded frame must answer no-spinner even once the live spinner shows.
# After each open's first frame the row waits for every FirstView in the
# shell (shell/Ui/layout/FirstView.qml) to settle, and prints from that
# frame to the settle the longest deferred step, `longest_step_ms`, judged
# against nothing, since a step builds at least one whole row or block,
# such as one Settings field row, the smallest unit a page defers. A block's
# step runs from its start to the end of the block's load, which the
# engine's incubation pauses only once the block's objects are created and
# between their bindings and completion handlers, so the figure bounds
# from above the longest span the block holds the GUI thread. No gap
# between frames is judged: the nested window draws only when asked,
# so a gap holds idle time (an idle Theme browser read p99 148 ms and an
# idle Power pane 289-457 ms in run 20261121T103920Z-5534). The content
# the first frame shows must be the content shown once the views settle,
# and the initial focus target must be built at that frame and hold active
# focus once settled: a first view that leaves part of the viewport to the
# steps, or an empty first frame, fails. The Settings Voice page opens
# through a link that reveals a field: open() names the field's row as
# the page's FirstView target and reveals it in its own turn (vgs.settings
# PluginPage `open`), so the first view builds the row, every row above it
# and the room below it, and the first frame shows the revealed page,
# which must be what it shows once settled, as at every other place. An
# instance that builds through no FirstView defers nothing and takes no
# content check (scripts/smoke/open-split.py `content`).
# Each named place has separate first-open and reopen ceilings for sync_ms
# and first_content_ms, derived from the spread beside the table. harness.sh's
# latency_pressure_check judges each figure by the world CPU pressure over
# its open: an open above latency_pressure_limit is not measured, and one
# whose pressure is unread fails. In scoped validation Power uses two
# openings of the selected base around the candidate in the same world.
# The matched Home trace VGS-2826-trace-1796436192-29813 at 1x and 0.0%
# pressure passed unchanged Power and refused 100 ms planted in its
# attachment on all three sync checks. A checkout without an explicit
# validation base compares against HEAD. A bare export uses the table.
# Add Widget with 50 ms added during its
# first build must exceed its sync ceiling at or below that pressure. A
# System copy whose FirstView builds every part before its first frame
# must also exceed a ceiling. A System copy with 300 ms planted during
# attachment must read attach_ms of at least 300. The row fails an open
# that answers no ok and a reading missing a figure. Teardown probes hide System in
# the turn after its summon and while its views build, turn the Themes
# plugin off while its panel builds (System is always on, and the Themes
# panel builds in steps for over a second after its first frame), and
# switch a System pane while its views build; the teardown shell's log,
# read whole as the next shell starts, must then hold no lifetime refusal
# and no script error.
# The class sweep reads `shell listPlugins`, each plugin's source from the
# probe and the summonable kinds from PluginLogic.js (open-split.py
# `sweep`):
# every bundled plugin a present requirement set allows is enabled on one
# fresh shell, and every summonable entry and every pane it finds is
# opened once with `{}`, each pane in a System window, and read; every
# host command a default-set service runs at start reaches the default
# set's stand-ins (harness.sh default_set_world), as on a default-set
# start. The polkit, sudo and lock plugins stay off, since the sandbox cannot meet
# the host authentication each needs, and Jarvis, measured on its fixture
# shell; a plugin a missing requirement keeps off is named with it. The
# places above are the discovery's floor: a listing that does not show one
# fails. Each sweep open must answer ok and stamp its first frame, and the
# sweep shell's log is read as every other shell's is; the readings are
# printed and judged against nothing, since no before reading exists for
# them. A surface added later comes under the sweep with no row edit, and
# its first reading is its before reading. Since the sweep opens what the
# listing holds, the input line names the plugin tree.
# On the candidate tree, a pane switch must tear the previous pane's
# FirstView down only after the new pane's first frame, so that frame never
# waits on the teardown.
# Figures are the shell's own GUI-thread Date.now() stamps in integer ms.
# The row waits for each frame and settle stamp with expect_poll's 200 ms
# interval, which enters no figure. A frame is Qt queueing it, not the compositor
# presenting it, and a pane mounted in a shown window can read one frame
# early when a frame already in flight swaps after its build. A fresh shell
# starts with the QML disk cache the earlier shells of its tree left, as a
# second login does.
# loads: scripts/smoke/rows/device-fakes.sh -- state another row leaves
# loads: shell/plugins/vgs.jarvis/backend/skills/*.md -- a run-time load: a page, view or entry the core builds by a computed name
# loads: .agents/skills/jarvis/* -- a load past a process the row runs, or a copy
# loads: shell/plugins/* -- a startup file the row observes
# loads: scripts/fixtures/jarvis/* -- a fixture a harness function the row calls starts or reads
# loads: scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan -- loads past the mutation process the row runs
# loads: shell/Core/Plugins.qml shell/Hosts/PluginSlot.qml shell/Hosts/SummonHost.qml shell/Hosts/PaneHost.qml shell/Ui/layout/FirstView.qml -- the timing helper instruments these files in the disposable copy
set -euo pipefail
source "$source_repo/scripts/smoke/jarvis-console.sh"
# The Jarvis fixtures log the set jarvis.sh declares.
expected_errors+=("${jarvis_provoked_errors[@]}")
devices_ready open-split || return 0

open_split_py="$source_repo/scripts/smoke/open-split.py"
open_split_out="$smoke_log_dir/open-split"
open_split_config="$sandbox/open-split-shell.json"
open_split_tree="$sandbox/tree-open-split"
open_split_own=""
mkdir -p -- "$open_split_out"
cp -- "$home/.config/vgshell/shell.json" "$open_split_config"

# The Jarvis places' state, undone by open_split_jarvis_end: words of
# requirements, asks and enabled.
open_split_jarvis_state=""
open_split_jarvis_end() {
  [[ $open_split_jarvis_state != *enabled* ]] || jarvis_disable
  [[ $open_split_jarvis_state != *asks* ]] || jarvis_asks_restore
  if [[ -n $open_split_jarvis_state ]]; then
    user_config_restore "$open_split_config" || fail "open-split: jarvis: the configuration copy is not restored"
    expect "open-split: jarvis: the fixture shell's configuration is restored" ok ipc shell reloadConfig
  fi
  [[ $open_split_jarvis_state != *requirements* ]] || jarvis_restore_requirements "$jarvis_fixture_shim"
  open_split_jarvis_state=""
}
# The default set's stand-ins, which the sweep plants and the restore
# takes back.
open_split_world="$sandbox/open-split-world"
open_split_motion_theme="$home/.config/vgshell/theme.json"
open_split_saved_theme="$sandbox/open-split-theme.json"
open_split_motion_changed=false
open_split_restore_motion() {
  [[ $open_split_motion_changed == true ]] || return 0
  if [[ -f $open_split_saved_theme ]]; then
    mv -T -- "$open_split_saved_theme" "$open_split_motion_theme" || return 1
  else
    rm -f -- "$open_split_motion_theme" || return 1
  fi
  open_split_motion_changed=false
}
open_split_restore() {
  open_split_jarvis_end
  [[ -z $open_split_own ]] || row_log_read "open-split: $open_split_own shell log" "$instance_log"
  open_split_own=""
  stop_shell || return 1
  open_split_restore_motion || return 1
  default_set_world_restore "$open_split_world" || return 1
  user_config_restore "$open_split_config" || return 1
  start_shell "$repo" "$smoke_log_dir/open-split-restored.log"
}
smoke_row_abandon=(open_split_restore)

# The nested Hyprland writes a 1x scale as the integer 1 in its monitors JSON.
open_split_scale() { hypr -j monitors | py_reply 'import json,sys; s={m["scale"] for m in json.load(sys.stdin)}; print("1x" if s == {1} else json.dumps(sorted(s)))'; }
# open_split_shell PLACE TREE [CONFIG]: a fresh shell of TREE for PLACE,
# behind the device guard, with the plugins the places open enabled, once,
# as the user file then keeps them, and their services built. CONFIG
# replaces the user file while no shell runs, since a running shell reads
# and migrates it, and the plugins are enabled again in it.
open_split_plugins=(vgs.vpn vgs.system vgs.displays vgs.power vgs.themes)
open_split_enabled=false
open_split_shell() { # PLACE TREE [CONFIG]
  local id
  [[ -z $open_split_own ]] || row_log_read "open-split: $open_split_own shell log" "$instance_log"
  open_split_own=""
  stop_shell || return 1
  if [[ -n ${3-} ]]; then
    user_config_restore "$3" || { fail "open-split: $1: the configuration $3 is not restored"; return 1; }
    open_split_enabled=false
  fi
  start_shell "$2" "$smoke_log_dir/open-split-$1.log" || return 1
  open_split_own="$1"
  devices_ready "open-split: $1" || return 1
  expect "open-split: $1: the nested output draws at 1x" 1x open_split_scale
  for id in "${open_split_plugins[@]}"; do
    [[ $open_split_enabled == true ]] || expect "open-split: $1: enabling $id is allowed" ok ipc shell setPluginEnabled "$id" true
    expect_poll "open-split: $1: the $id service is built" True record_exists "$id"
  done
  # The Themes service reads its catalog once it starts, and a view that
  # opens before the answer draws its catalog rows when it lands, after
  # the first frame; the open waits for the answer, so the first frame
  # reads the build, not the read.
  expect_poll "open-split: $1: the Themes service holds its catalog answer" read open_split_themes_read
  open_split_enabled=true
}
# open_split_themes_read: `read` once the Themes service holds a catalog
# answer, its entries or its refusal, else `pending`.
open_split_themes_read() {
  ipc smoke readInstance service vgs.themes catalog | py_reply 'import json,sys
v=json.load(sys.stdin)
print("read" if isinstance(v, dict) and (isinstance(v.get("entries"), list) or v.get("reason") is not None) else "pending")'
}

# open_split_figure READING_JSON FIGURE: the open's FIGURE in ms, or
# nothing when the reading holds no whole number there, which
# latency_pressure_verdict reads as unread.
open_split_figure() { # READING_JSON FIGURE
  python3 -c 'import json,sys; o=json.load(open(sys.argv[1]))["open"] or {}; v=o.get(sys.argv[2]); print(v if isinstance(v, int) and not isinstance(v, bool) else "")' "$1" "$2"
}
# open_split_pressure READING_JSON: the world CPU pressure over the open.
open_split_pressure() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["cpu_some_pct"])' "$1"; }
# Home calibration used scripts/qml-smoke.sh --rows open-split in
# calib-1 through calib-5 on main e98adecd2, then proof-d58c/run-1 through
# run-5 and scripts/validate range run 20261204T010942Z-12799 on the
# product tree of main 5599a42d8. The proof-902a runs 1–4 used the
# same product tree after the render refresh to main 4ca7b7688.
# Four worlds ran at once on an AMD Ryzen 9 9950X, 2026-12-04 UTC, with
# nested output at 1x and world CPU pressure at 0.0–0.5% over the
# measured opens. The later row samples saw host load1 of 5.91–39.92.
# The fixtures and QML cache are as described above. VGS-2826 holds the
# raw readings. Each ceiling covers the maximum plus the measured range
# or 10 ms, whichever is larger, rounded up to 5 ms. Add Widget's first
# sync keeps 85 ms, covering its normal spread while rejecting the
# planted 50 ms slowdown.
# Each entry gives its first and reopen (sync_ms, first_content_ms) pairs,
# then the plugin directories used by that opening. Pane selections
# include System and the pane left behind during the switch.
declare -A open_split_places=(
  [jarvis-chat]="445 210 295 190 vgs.jarvis vgs.voice"  # 235–339 / 131–170; 178–236 / 124–156
  [voice-settings]="1665 320 1830 485 vgs.settings vgs.jarvis vgs.voice"  # 825–1243 / 261–289; 754–1291 / 259–371
  [vpn-panel]="410 215 415 295 vgs.vpn vgs.network"  # 307–357 / 161–186; 269–342 / 154–224
  [tailscale-panel]="270 150 - - vgs.tailscale vgs.network"  # 176–221 / 88–118
  [system-displays]="540 370 500 475 vgs.system vgs.displays"  # 435–486 / 333–350; 395–446 / 321–397
  [pane-vpn]="335 65 360 65 vgs.system vgs.vpn vgs.network vgs.displays"  # 282–308 / 49–54; 255–306 / 46–54
  [pane-power]="195 75 175 130 vgs.system vgs.power vgs.vpn vgs.network"  # 155–173 / 51–62; 127–151 / 28–77
  [pane-displays]="670 135 495 100 vgs.system vgs.displays vgs.power"  # 351–510 / 55–94; 328–410 / 54–75
  [add-widget]="85 70 50 90 vgs.bar"  # 47–72 / 38–52; 28–36 / 35–62
  [themes-panel]="100 65 100 125 vgs.themes"  # 73–85 / 46–52; 38–69 / 43–82
  [theme-browser]="80 130 45 85 vgs.themes"  # 34–56 / 57–92; 22–31 / 55–70
)
# Shared UI, hosts, runtime, and inputs of the fixture shell and catalog.
# Manager and pane catalogs read other manifests, even when their entry
# points are never opened in this measurement.
open_split_common_inputs=(
  shell/Ui shell/Commons shell/Hosts shell/Core shell/shell.qml shell/assets
  'shell/plugins/*/manifest.json'
  shell/plugins/vgs.ui shell/plugins/vgs.motion shell/plugins/vgs.glass
  shell/plugins/vgs.themes
  bin config themes VERSION packaging/install-system.sh packaging/install-tree.manifest
  scripts/smoke/harness.sh scripts/smoke/Probe.qml scripts/smoke/devices.sh
  scripts/smoke/open-split.py scripts/smoke/rows/open-split.sh scripts/smoke/fixtures
  scripts/smoke/rows/device-fakes.sh scripts/smoke/jarvis-console.sh
  scripts/fixtures/jarvis .agents/skills/jarvis
)
# open_split_content OFFSET KIND ID HOST_KEY: `held` when the open's first
# frame shows its settled content and focus target, or the instance builds
# through no FirstView, else the reader's verdict.
open_split_content() { # OFFSET KIND ID HOST_KEY
  local settled_content verdict
  settled_content="$(ipc smoke openSplitContent "$4" "$3")" || settled_content=unread
  verdict="$(python3 "$open_split_py" content "$instance_log" "$1" "$2" "$3" "$settled_content")" || return 1
  [[ $verdict == equal || $verdict == no-view ]] && echo held || echo "$verdict"
}
# open_split_read PLACE OPEN KIND ID OPEN_FN: one open of PLACE through
# OPEN_FN, read from the running shell's log after its size before the
# open into open-split/PLACE-OPEN.json; `open_split_offset` keeps that
# size. Nonzero when a figure is missing.
open_split_offset=0
open_split_read() { # PLACE OPEN KIND ID OPEN_FN
  local place="$1" open="$2" kind="$3" id="$4" start_us start_ms pressure
  open_split_offset="$(stat -c %s -- "$instance_log")" || { fail "open-split: $place $open: the shell log is unreadable"; return 1; }
  start_us="$(cpu_some_us)"
  start_ms="$(now_ms)"
  if ! "$5"; then fail "open-split: $place $open: the open was refused"; return 1; fi
  expect_poll "open-split: $place $open: the opened window's first frame is stamped" framed \
    python3 "$open_split_py" framed "$instance_log" "$open_split_offset" "$kind" "$id"
  expect_poll "open-split: $place $open: every first view settles" settled \
    python3 "$open_split_py" settled "$instance_log" "$open_split_offset"
  pressure="$(cpu_some_pct "$start_us" "$(cpu_some_us)" "$(( $(now_ms) - start_ms ))")"
  if python3 "$open_split_py" reading "$instance_log" "$open_split_offset" "$kind" "$id" "$place" "$open" "$pressure" "$open_split_out/$place-$open.json"; then
    ok "open-split: $place $open: every split figure is read"
  else
    fail "open-split: $place $open: a split figure is missing"
    return 1
  fi
}
open_split_check_time() { # NAME MS CPU_SOME_PCT CEILING SCOPE
  local name="$1" ms="$2" pressure="$3" ceiling="$4" scope="$5"
  if [[ $scope == untouched && $pressure == 0.0 &&
        $(latency_pressure_verdict "$ms" "$pressure" "$ceiling") == over ]]; then
    printf '  latency_%s_ms=%s budget_ms=%s cpu_some_pct=%s result=over-untouched\n' \
      "$name" "$ms" "$ceiling" "$pressure"
  else
    latency_pressure_check open-split "$name" "$ms" "$pressure" "$ceiling"
  fi
}
open_split_check_times() { # PLACE OPEN [READING_JSON [PATHS_FILE [PRESSURE]]]
  local place="$1" open="$2" reading="${3:-$open_split_out/$1-$2.json}"
  local paths="${4-$qml_smoke_attempt/open-split-paths}" pressure scope=unknown
  local sync_ceiling content_ceiling reopen_sync reopen_content
  local -a plugins
  read -r -a plugins <<<"${open_split_places[$place]-}"
  sync_ceiling="${plugins[0]-}" content_ceiling="${plugins[1]-}"
  reopen_sync="${plugins[2]-}" reopen_content="${plugins[3]-}"
  if [[ $open == reopen-* ]]; then
    sync_ceiling="$reopen_sync" content_ceiling="$reopen_content"
  fi
  pressure="${5-}"
  if [[ -z $pressure ]]; then pressure="$(open_split_pressure "$reading")" || pressure=unread; fi
  if [[ $place != pane-power && $pressure == 0.0 && -n $paths && ${#plugins[@]} -gt 4 ]]; then
    plugins=("${plugins[@]:4}")
    scope="$(python3 -B "$open_split_py" timing-scope "$paths" \
      "${open_split_common_inputs[@]}" "${plugins[@]/#/shell/plugins/}")" || scope=unknown
  fi
  open_split_check_time "${place}_${open}_sync" "$(open_split_figure "$reading" sync_ms)" "$pressure" "$sync_ceiling" "$scope"
  open_split_check_time "${place}_${open}_first_content" "$(open_split_figure "$reading" first_content_ms)" "$pressure" "$content_ceiling" "$scope"
}
# Run the ordinary first-open check on the planted reading. Keep its
# verdict and failure tally private so the planted failure does not fail
# the containing row. Require both measurements and the intended miss.
open_split_expect_over() { # PLACE READING_JSON sync|either LABEL
  local place="$1" reading="$2" required="$3" label="$4" trace="${2%.json}-verdict.log"
  local counts failed skipped metric pressure result sync=result=unread content=result=unread sync_pressure=unread
  if ! counts="$(
    failures=0; behaviour_failures=0; not_measured_rows=()
    smoke_check_fd=""
    open_split_check_times "$place" first "$reading" "" >"$trace" 2>&1 || exit 1
    printf '%s %s\n' "$failures" "${#not_measured_rows[@]}"
  )"; then
    fail "control: $label: the timing check could not run ($trace)"
    return
  fi
  IFS=' ' read -r failed skipped <<<"$counts"
  while IFS=' ' read -r metric _ pressure result; do
    case "${metric%%=*}" in
      "latency_${place}_first_sync_ms") sync="$result"; sync_pressure="${pressure#cpu_some_pct=}" ;;
      "latency_${place}_first_first_content_ms") content="$result" ;;
    esac
  done <"$trace"
  if [[ $sync == result=unmeasured && $content == result=unmeasured && $failed == 0 && $skipped == 2 ]]; then
    not_measured open-split "control-$place-cpu_some_pct=$sync_pressure-above-$latency_pressure_limit"
  elif [[ $sync =~ ^result=(within|over)$ && $content =~ ^result=(within|over)$ && $failed =~ ^[12]$ && $skipped == 0 &&
          ( $sync == result=over || ( $required == either && $content == result=over ) ) ]]; then
    ok "control: $label fails its timing check ($trace)"
  else
    fail "control: $label: want $required over, got sync=${sync#result=} first_content=${content#result=} failures=$failed unmeasured=$skipped ($trace)"
  fi
}
# The same planted late reading uses the ordinary judge with a known
# untouched diff and controlled pressure. Keep fixture tallies private.
open_split_check_scope_control() { # READING_JSON
  local reading="$1" paths="$sandbox/open-split-control-paths"
  local trace="$open_split_out/slow-scope-verdict.log" pressure path want tally counts
  while read -r pressure path want tally; do
    printf '%s\0' "$path" >"$paths"
    if ! counts="$(
      failures=0; behaviour_failures=0; not_measured_rows=()
      smoke_check_fd=""
      open_split_check_times add-widget first "$reading" "$paths" "$pressure" >"$trace.$pressure-$want" 2>&1 || exit 1
      printf '%s %s\n' "$failures" "${#not_measured_rows[@]}"
    )"; then
      fail "control: Add Widget scope check could not run ($trace.$pressure-$want)"
      continue
    fi
    if [[ $counts =~ ^$tally$ ]] &&
        grep -q "^  latency_add-widget_first_sync_ms=.* result=$want$" "$trace.$pressure-$want"; then
      ok "control: Add Widget scope at $pressure gives $want ($trace.$pressure-$want)"
    else
      fail "control: Add Widget scope at $pressure wanted $want, got tallies $counts ($trace.$pressure-$want)"
    fi
  done <<'CASES'
0.0 shell/plugins/vgs.clock/Widget.qml over-untouched 0[[:space:]]0
0.0 shell/plugins/vgs.clock/manifest.json over [12][[:space:]]0
0.1 shell/plugins/vgs.clock/Widget.qml over [12][[:space:]]0
2.9 shell/plugins/vgs.clock/Widget.qml unmeasured 0[[:space:]]2
unread shell/plugins/vgs.clock/Widget.qml unread 2[[:space:]]0
CASES
}

# open_split_teardown MODE PANE_ID: the previous pane's teardown in the
# shell log after `open_split_offset`, read in line order since stamps share
# milliseconds. A previous view is one that is `gone` with no `view` stamp
# after the offset. MODE torn prints `torn` once one is gone, else
# `pending`; MODE after prints `after` when the first such `gone` follows
# PANE_ID's first pane `frame`, `before` when it precedes it, and `unread`
# when either is missing.
open_split_teardown() { # MODE PANE_ID
  python3 - "$instance_log" "$open_split_offset" "$1" "$2" <<'PY'
import json, re, sys
log, offset, mode, pane = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
with open(log, "rb") as source:
    source.seek(offset)
    text = source.read().decode(errors="replace")
events = []
for line in text.splitlines():
    found = re.search(r"open-split: (.*?)\s*$", line)
    if found is not None:
        events.append(json.loads(found.group(1)))
born = {e["id"] for e in events if e["kind"] == "view" and e["e"] == "view"}
gone = next((at for at, e in enumerate(events)
             if e["kind"] == "view" and e["e"] == "gone" and e["id"] not in born), None)
if mode == "torn":
    print("pending" if gone is None else "torn")
else:
    frame = next((at for at, e in enumerate(events)
                  if e["e"] == "frame" and (e["kind"], e["id"]) == ("pane", pane)), None)
    print("unread" if gone is None or frame is None else "after" if gone > frame else "before")
PY
}
open_split_system_height_ready() {
  local requested native
  requested="$(ipc smoke windowFitState window vgs.system | py_reply 'import json,sys; print(json.load(sys.stdin).get("contentHeight", ""))')" || return
  native="$(one_window "System Settings" | py_reply 'import json,sys; print(json.load(sys.stdin)[3])')" || return
  [[ $requested =~ ^[1-9][0-9]*$ && $requested == "$native" ]] && echo true || echo false
}
# open_split_measure PLACE OPEN KIND ID OPEN_FN HOST_KEY: judge this
# place's timing and first-frame content; a pane on the candidate tree,
# always opened by a switch from a holder pane, also its predecessor's
# teardown. The Power comparison's base legs run the base revision's
# PaneHost, so they take no teardown check.
open_split_measure() { # PLACE OPEN KIND ID OPEN_FN HOST_KEY
  local holder_height=""
  if [[ $1 == pane-power && $2 == first ]]; then
    expect_poll "open-split: VPN's native viewport has its requested height" true open_split_system_height_ready
    holder_height="$(ipc smoke windowFitState window vgs.system | py_reply 'import json,sys; print(json.load(sys.stdin)["contentHeight"])')" || return 1
  fi
  local place="$1" open="$2"
  if open_split_read "$place" "$open" "$3" "$4" "$5"; then
    [[ ${open_split_power_capture:-false} == true ]] || open_split_check_times "$place" "$open"
  fi
  if [[ $3 == pane && $place != power-base-before && $place != power-base-after ]]; then
    expect_poll "open-split: $place $open: the previous pane is torn down" torn open_split_teardown torn "$4"
    expect "open-split: $place $open: the previous pane is torn down after the new pane's first frame" after \
      open_split_teardown after "$4"
  fi
  expect "open-split: $place $open: the first frame shows the settled content and its focus target" held \
    open_split_content "$open_split_offset" "$3" "$4" "$6"
  if [[ -n $holder_height ]]; then
    expect "open-split: Power's first frame keeps the VPN viewport height" "$holder_height" \
      python3 "$open_split_py" frame-height "$instance_log" "$open_split_offset" pane vgs.power
  fi
}
# open_split_place PLACE KIND ID HOST_KEY OPEN_FN CLOSE_FN: the
# first open and two reopens, the surface destroyed after each.
open_split_place() { # PLACE KIND ID HOST_KEY OPEN_FN CLOSE_FN
  local open
  for open in first reopen-1 reopen-2; do
    open_split_measure "$1" "$open" "$2" "$3" "$5" "$4" || return 1
    if ! "$6"; then fail "open-split: $1 $open: the close was refused"; return 1; fi
    expect_poll "open-split: $1 $open: the surface is destroyed before the next open" 0 ipc smoke pluginInstances "$4" "$3"
  done
}

open_split_summon() { [[ $(ipc shell summon "$1" "$2" "$3") == ok ]]; } # KIND ID PAYLOAD
open_split_hide() { [[ $(ipc shell hide "$1" "$2") == ok ]]; } # KIND ID
open_split_enter() { [[ $(ipc smoke invokeInstance window vgs.system enterPane "$1") == ok ]]; } # PANE
open_split_chat_open() { open_split_summon window vgs.jarvis '{}'; }
open_split_chat_close() { open_split_hide window vgs.jarvis; }
open_split_voice_open() { click_item window:Jarvis window vgs.jarvis RowAction "Voice settings"; }
open_split_voice_close() { open_split_hide window vgs.settings; }
open_split_vpn_open() { open_split_summon panel vgs.vpn '{}'; }
open_split_vpn_close() { open_split_hide panel vgs.vpn; }
open_split_tailscale_open() { open_split_summon panel vgs.tailscale '{}'; }
open_split_tailscale_state() {
  ipc smoke statusValues vgs.tailscale | py_reply 'import json,sys; print(json.load(sys.stdin).get("tailscale", {}).get("state", "unpublished"))'
}
open_split_reply_waiting() { if [[ -s $1 ]]; then echo waiting; else echo pending; fi; }
# The reply file is restored before the next shell. The marker is unique
# to this shell; the stand-in copies the reply before acknowledging it.
open_split_tailscale() { # PLACE TREE EXPECTED_FRAME
  local place="$1" tree="$2" expected="$3" marker="open-split-$1" saved="$sandbox/$1-tailscale.json"
  local fixture="$source_repo/scripts/fixtures/tailscale" reply="$devices_dir/replies/tailscale.json"
  local status_doc
  open_split_shell "$place" "$tree" || return 1
  if [[ -f $open_split_motion_theme ]]; then
    cp -- "$open_split_motion_theme" "$open_split_saved_theme" || return 1
  fi
  open_split_motion_changed=true
  printf '%s\n' '{"schemaVersion":1,"name":"open-split-motion-off","tokens":{"motion":{"scale":0}}}' >"$open_split_motion_theme.tmp" || return 1
  mv -T -- "$open_split_motion_theme.tmp" "$open_split_motion_theme" || return 1
  expect_poll "open-split: $place: the flyout has no entry motion" 0 ipc smoke themeValue motion.flyout.travel.duration
  expect "open-split: $place: reset the Tailscale service" ok ipc shell setPluginEnabled vgs.tailscale false
  expect_poll "open-split: $place: Tailscale's old service is gone" False record_exists vgs.tailscale
  if [[ -f $reply ]]; then cp -- "$reply" "$saved" || return 1; fi
  device_reply tailscale 0 '1.104.1' --version
  device_reply tailscale 0 "$(id -un)" get operator
  # loads: scripts/fixtures/tailscale/accounts.json -- the stand-in's saved-account list
  device_reply tailscale 0 "$(<"$fixture/accounts.json")" switch --list --json
  # loads: scripts/fixtures/tailscale/suggest.txt -- the stand-in's suggestion after the released status
  device_reply tailscale 0 "$(<"$fixture/suggest.txt")" exit-node suggest
  # The first-status check needs no socket query: use userspace networking.
  # loads: scripts/fixtures/tailscale/sheet.json -- the released status document
  status_doc="$(python3 -c 'import json,sys; v=json.load(open(sys.argv[1])); v["TUN"] = False; print(json.dumps(v))' "$fixture/sheet.json")" || return 1
  device_reply tailscale 0 "$status_doc" status --json
  python3 - "$reply" "$marker" <<'PY'
import json, os, sys
path, marker = sys.argv[1:]
with open(path) as source:
    rows = json.load(source)
next(row for row in rows if row["argv"] == ["status", "--json"])["wait"] = marker
with open(path + ".next", "w") as out:
    json.dump(rows, out)
os.replace(path + ".next", path)
PY
  expect "open-split: $place: enable Tailscale" ok ipc shell setPluginEnabled vgs.tailscale true
  expect_poll "open-split: $place: the first status reply is held" waiting open_split_reply_waiting "$devices_dir/$marker.waiting"
  expect "open-split: $place: status has not settled" checking open_split_tailscale_state
  if open_split_read "$place" first panel vgs.tailscale open_split_tailscale_open; then
    if [[ $expected == no-spinner ]]; then
      expect_poll "open-split: $place: the delayed spinner has since appeared" true \
        ipc smoke readMatchingDescendant panel vgs.tailscale Spinner objectName tailscale-loading visible
    fi
    expect "open-split: $place: first frame while the reply is held" "$expected" \
      python3 "$open_split_py" tailscale-loading "$instance_log" "$open_split_offset"
    [[ $expected != loading ]] || open_split_check_times "$place" first
  fi
  expect "open-split: $place: the frame preceded the service reply" checking open_split_tailscale_state
  touch -- "$devices_dir/$marker"
  expect_poll "open-split: $place: Tailscale publishes the released status" running open_split_tailscale_state
  expect_poll "open-split: $place: the connection line replaces loading" true \
    ipc smoke readMatchingDescendant panel vgs.tailscale Label objectName tailscale-state visible
  expect "open-split: $place: Tailscale closes" ok ipc shell hide panel vgs.tailscale
  expect "open-split: $place: Tailscale disables" ok ipc shell setPluginEnabled vgs.tailscale false
  if [[ -f $saved ]]; then mv -- "$saved" "$reply"; else device_reply_clear tailscale; fi
  open_split_restore_motion
}
open_split_system_open() { open_split_summon window vgs.system '{"pane":"vgs.displays"}'; }
open_split_system_close() { open_split_hide window vgs.system; }
open_split_widget_open() { open_split_summon window vgs.bar "{\"screen\":\"$(first_name)\",\"x\":40}"; }
open_split_widget_close() { open_split_hide window vgs.bar; }
open_split_panel_open() { open_split_summon panel vgs.themes '{}'; }
open_split_panel_close() { open_split_hide panel vgs.themes; }
open_split_browser_open() { open_split_summon overlay vgs.themes '{}'; }
open_split_browser_close() { open_split_hide overlay vgs.themes; }
open_split_pane_target=""
open_split_pane_holder=""
open_split_pane_open() { open_split_enter "$open_split_pane_target"; }
open_split_pane_close() { open_split_enter "$open_split_pane_holder"; }

# open_split_pane PLACE PANE HOLDER [CONFIG]: PANE selected three times in a
# System window opened on HOLDER, which each close selects again, on a shell
# open_split_shell starts with CONFIG.
open_split_pane() { # PLACE PANE HOLDER [CONFIG]
  open_split_shell "$1" "$open_split_tree" "${4-}" || return 1
  expect "open-split: $1: System opens on $3" ok ipc shell summon window vgs.system "{\"pane\":\"$3\"}"
  expect_poll "open-split: $1: System mounts $3" "[\"$3\"]" window_panes
  open_split_pane_target="$2"
  open_split_pane_holder="$3"
  open_split_place "$1" pane "$2" window open_split_pane_open open_split_pane_close || return 1
  expect "open-split: $1: System closes" ok ipc shell hide window vgs.system
}

# Power starts a fresh shell for each leg in the same fixture world.
# The candidate sits between two copies of the selected validation base.
# Each leg starts from the world's seed configuration, which its own shell
# migrates.
open_split_power() {
  local archived="$qml_smoke_attempt/open-split-base" revision leg phase
  local open_split_tree="$open_split_tree" open_split_power_capture=true
  if [[ -z ${qml_smoke_power_base:-} ]]; then
    printf 'open-split: place=pane-power comparison=unavailable\n'
    open_split_power_capture=false
    open_split_pane pane-power vgs.power vgs.vpn
    return
  fi
  if ! read -r revision <"$archived/revision" || [[ $revision != "$qml_smoke_power_base" ]]; then
    fail "open-split: pane-power: unread base $qml_smoke_power_base"
    return 1
  fi
  for leg in power-base-before pane-power power-base-after; do
    open_split_tree="$sandbox/tree-$leg"
    if [[ $leg == pane-power ]]; then
      copy_tree "$leg" || return 1
    else
      copy_tree "$leg" "$archived" &&
        tree_smoke_observer "$source_repo" "$open_split_tree" || return 1
    fi
    python3 -B "$open_split_py" prepare "$open_split_tree" || return 1
    printf 'open-split: power-leg=%s base=%s load1=%s\n' "$leg" "$revision" "$(load_average)"
    open_split_pane "$leg" vgs.power vgs.vpn "$sandbox/seed-shell.json" || return 1
  done
  for phase in first reopen-1 reopen-2; do
    open_split_power_phase "$phase" "$revision"
  done
}

open_split_power_phase() { # PHASE REVISION
  local phase="$1" revision="$2" comparison metric ms budget before after pressure status=0
  local before_pressure after_pressure
  comparison="$(python3 -B "$open_split_py" power-pair "$phase" "$latency_pressure_limit" \
      "$open_split_out/power-base-before-$phase.json" "$open_split_out/pane-power-$phase.json" \
      "$open_split_out/power-base-after-$phase.json")" || status=$?
  case "$status" in
    0) ;;
    77) not_measured open-split "pane-power-$phase-unmatched-pressure"; return ;;
    *) fail "open-split: pane-power $phase: unread comparison against $revision"; return ;;
  esac
  while read -r metric ms budget before after before_pressure pressure after_pressure; do
    printf 'open-split: place=pane-power open=%s metric=%s base=%s before_ms=%s after_ms=%s pressure=%s,%s,%s\n' \
      "$phase" "$metric" "$revision" "$before" "$after" "$before_pressure" "$pressure" "$after_pressure"
    latency_pressure_check open-split "pane-power_${phase}_$metric" "$ms" "$pressure" "$budget"
  done <<<"$comparison"
}

# The fixture copies the harness tree, $repo, which carries the probe and
# the Jarvis fixture world; $source_repo is the checkout and carries neither.
open_split_jarvis() {
  jarvis_fixture_copy open-split-jarvis "$repo" "" || return 1
  python3 -B "$open_split_py" prepare "$sandbox/tree-open-split-jarvis" || return 1
  jarvis_fixture_begin "$sandbox/tree-open-split-jarvis" || return 1
  open_split_own=jarvis
  devices_ready "open-split: jarvis" || return 1
  expect "open-split: jarvis: the nested output draws at 1x" 1x open_split_scale
  open_split_jarvis_state=requirements
  jarvis_setup_requirements "$jarvis_fixture_shim" || return 1
  open_split_jarvis_state+=" asks"
  jarvis_asks_fixture "$source_repo" || return 1
  expect "open-split: jarvis: the fixture shell selects its private package Home" ok ipc shell reloadConfig
  "$node_bin" "$source_repo/scripts/fixtures/jarvis/scripted.js" \
    "$jarvis_fixture_tree/shell/plugins/vgs.jarvis/backend/jarvisd.js" "$sandbox/open-split-gates" --duplex || return 1
  jarvis_rescan || return 1
  open_split_jarvis_state+=" enabled"
  jarvis_enable
  open_split_place jarvis-chat window vgs.jarvis window open_split_chat_open open_split_chat_close || return 1
  expect "open-split: Jarvis Chat opens for its Voice settings link" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "open-split: Chat shows the Voice settings link under a speech-only voice" true ipc smoke readInstance window vgs.jarvis speechOnly
  open_split_place voice-settings window vgs.settings window open_split_voice_open open_split_voice_close || return 1
  expect "open-split: Jarvis Chat closes" ok ipc shell hide window vgs.jarvis
}

open_split_jarvis || fail "open-split: the Jarvis places were not measured"
open_split_jarvis_end

copy_tree open-split
python3 -B "$open_split_py" prepare "$open_split_tree"
if open_split_shell vpn-panel "$open_split_tree"; then
  open_split_place vpn-panel panel vgs.vpn panel open_split_vpn_open open_split_vpn_close || true
fi
open_split_tailscale tailscale-panel "$open_split_tree" loading || fail "open-split: Tailscale's held reply was not measured"
copy_tree open-split-tailscale-control
open_split_tailscale_control_tree="$sandbox/tree-open-split-tailscale-control"
if python3 -B "$open_split_py" prepare "$open_split_tailscale_control_tree" &&
    python3 -B "$open_split_py" delay-tailscale-spinner "$open_split_tailscale_control_tree"; then
  open_split_tailscale tailscale-control "$open_split_tailscale_control_tree" no-spinner ||
    fail "open-split: Tailscale's late-spinner control was not measured"
else
  fail "open-split: Tailscale's late-spinner control could not be prepared"
fi
if open_split_shell system-displays "$open_split_tree"; then
  open_split_place system-displays window vgs.system window open_split_system_open open_split_system_close || true
fi
open_split_pane pane-vpn vgs.vpn vgs.displays || true
open_split_power || fail "open-split: the Power pane comparison could not run"
# The Power legs leave the seed's configuration under a base shell, which
# cannot read the row's own, so the next shell restores it.
open_split_pane pane-displays vgs.displays vgs.power "$open_split_config" || true
if open_split_shell add-widget "$open_split_tree"; then
  open_split_place add-widget window vgs.bar window open_split_widget_open open_split_widget_close || true
fi
if open_split_shell themes-panel "$open_split_tree"; then
  open_split_place themes-panel panel vgs.themes panel open_split_panel_open open_split_panel_close || true
fi
if open_split_shell theme-browser "$open_split_tree"; then
  open_split_place theme-browser overlay vgs.themes overlay open_split_browser_open open_split_browser_close || true
fi

# Open Add Widget first in this shell, as in its measured case. Its
# planted 50 ms must contribute to sync_ms. The 300 ms planted during
# System's attachment then verifies the attachment stamps separately.
open_split_attach() { # READING_JSON KIND ID
  python3 -c 'import json,sys; b=[r for r in json.load(open(sys.argv[1]))["builds"] if (r["kind"], r["id"]) == tuple(sys.argv[2:])]; print(b[0]["attach_ms"] if b and b[0]["attach_ms"] is not None else "absent")' "$@"
}
open_split_plant_widget_delay() {
  python3 -B - "$source_repo/scripts/smoke" "$sandbox" <<'PYSLOW'
import os
import sys

sys.path.insert(0, sys.argv[1])
# loads: scripts/smoke/mutation_core.py -- sys.path gets the owned source tree from Bash
from mutation_core import AddBinding, mutate_named_tree

mutate_named_tree(os.environ["VGSHELL_WORLD_ROOT"], sys.argv[2], "open-split-control", AddBinding(
    "shell/plugins/vgs.bar/AddWidget.qml", "FocusScope", "onShellChanged",
    "{ const end = Date.now() + 50; while (Date.now() < end) {} }", "shell", "root",
))
PYSLOW
}
copy_tree open-split-control
python3 -B "$open_split_py" prepare "$sandbox/tree-open-split-control"
if python3 -B "$repo/scripts/smoke/mutate.py" open-split-control "$sandbox" &&
    open_split_plant_widget_delay &&
    open_split_shell control "$sandbox/tree-open-split-control"; then
  if open_split_read slow first window vgs.bar open_split_widget_open; then
    open_split_slow_reading="$open_split_out/slow-first.json"
    open_split_slow_attach="$(open_split_attach "$open_split_slow_reading" window vgs.bar)" || open_split_slow_attach=unread
    if [[ ! $open_split_slow_attach =~ ^[0-9]+$ ]] || (( open_split_slow_attach < 50 )); then
      fail "control: the planted Add Widget delay reads attach_ms=$open_split_slow_attach, want at least 50"
    fi
    open_split_expect_over add-widget "$open_split_slow_reading" sync "Add Widget slowed by 50 ms"
    open_split_check_scope_control "$open_split_slow_reading"
  fi
  open_split_widget_close || fail "open-split: slow: the Add Widget close was refused"
  expect_poll "open-split: slow: Add Widget is destroyed before System opens" 0 ipc smoke pluginInstances window vgs.bar
  open_split_read control first window vgs.system open_split_system_open || true
  open_split_control_attach="$(open_split_attach "$open_split_out/control-first.json" window vgs.system)" || open_split_control_attach=unread
  if [[ $open_split_control_attach =~ ^[0-9]+$ ]] && (( open_split_control_attach >= 300 )); then
    ok "control: a planted 300 ms attachment cost reads in attach_ms ($open_split_control_attach ms)"
  else
    fail "control: the planted attachment cost read attach_ms=$open_split_control_attach, want at least 300"
  fi
  open_split_system_close || fail "open-split: control: the System close was refused"
else
  fail "open-split: the attachment control could not prepare or start its shell"
fi

# The control: a copy whose FirstView builds every shown part in its
# first view, so System builds whole before its first frame, must take
# System over its own ceiling. The Home calibration's eager System measured
# 626–734 ms sync and 471–536 ms first content.
copy_tree open-split-eager
python3 -B "$open_split_py" prepare "$sandbox/tree-open-split-eager"
if python3 -B "$repo/scripts/smoke/mutate.py" open-split-eager "$sandbox" \
    && open_split_shell eager "$sandbox/tree-open-split-eager"; then
  if open_split_read eager first window vgs.system open_split_system_open; then
    open_split_expect_over system-displays "$open_split_out/eager-first.json" either \
      "a first view that builds the whole System window"
  else
    fail "control: the eager System window was not read"
  fi
  open_split_system_close || fail "open-split: eager: the System close was refused"
else
  fail "open-split: the eager control could not prepare or start its shell"
fi

# Teardown while views build: each probe ends a surface the frame after its
# open, or in the turn after it. A lifetime refusal (shell/Core/Lifetime.js)
# throws, and a thrown error is a script error line the harness's log
# check fails (harness.sh row_log_read), which reads this shell's log whole
# as the next shell starts.
open_split_teardown() { # LABEL OPEN_FN END_FN HOST_KEY KIND ID WAIT_FRAME
  local offset
  offset="$(stat -c %s -- "$instance_log")" || { fail "open-split: teardown $1: the shell log is unreadable"; return 1; }
  if ! "$2"; then fail "open-split: teardown $1: the open was refused"; return 1; fi
  [[ $7 != true ]] || expect_poll "open-split: teardown $1: the first frame is stamped" framed python3 "$open_split_py" framed "$instance_log" "$offset" "$5" "$6"
  if ! "$3"; then fail "open-split: teardown $1: the end was refused"; return 1; fi
  expect_poll "open-split: teardown $1: the surface is gone" 0 ipc smoke pluginInstances "$4" "$6"
}
open_split_themes_off() { [[ $(ipc shell setPluginEnabled vgs.themes false) == ok ]]; }
if open_split_shell teardown "$open_split_tree"; then
  open_split_teardown "hide in the summon's turn" open_split_system_open open_split_system_close window window vgs.system false || true
  open_split_teardown "hide while System builds" open_split_system_open open_split_system_close window window vgs.system true || true
  open_split_teardown "turn Themes off while its panel builds" open_split_panel_open open_split_themes_off panel panel vgs.themes true || true
  expect "open-split: teardown: Themes turns back on" ok ipc shell setPluginEnabled vgs.themes true
  expect_poll "open-split: teardown: the vgs.themes service is built again" True record_exists vgs.themes
  expect "open-split: teardown: System opens on VPN" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "open-split: teardown: System mounts VPN" '["vgs.vpn"]' window_panes
  open_split_pane_target=vgs.displays
  open_split_pane_holder=vgs.power
  open_split_teardown "switch the pane while Displays builds" open_split_pane_open open_split_pane_close window pane vgs.displays true || true
  expect "open-split: teardown: System closes" ok ipc shell hide window vgs.system
fi

# The class sweep. The floor is the places measured above.
open_split_floor=(window/vgs.jarvis window/vgs.settings panel/vgs.vpn panel/vgs.tailscale window/vgs.system
  pane/vgs.vpn pane/vgs.power pane/vgs.displays window/vgs.bar panel/vgs.themes overlay/vgs.themes)
# open_split_until WANT CMD...: 0 once CMD prints WANT, polled every 200 ms
# for 10 s; 1 when it never does, after printing CMD's last answer; 2 when
# CMD fails, after printing its output and errors, so a reader that fails
# reads apart from a place that never draws.
open_split_until() { # WANT CMD...
  local want="$1" err="$sandbox/open-split-until.err" i got
  shift
  for i in $(seq 1 50); do
    if ! got="$("$@" 2>"$err")"; then
      printf '%s %s\n' "$got" "$(tr '\n' ' ' <"$err")"
      return 2
    fi
    [[ $got == "$want" ]] && return 0
    sleep 0.2
  done
  printf '%s\n' "$got"
  return 1
}
# open_split_sweep_open PLACE KIND ID OPEN...: one sweep open, which must
# answer ok and stamp its first frame; its figures are printed and judged
# against nothing. Nonzero only when the open did not answer ok, so the
# caller hides every surface it opened.
open_split_sweep_open() { # PLACE KIND ID OPEN...
  local place="$1" kind="$2" id="$3" offset reply got status=0
  shift 3
  offset="$(stat -c %s -- "$instance_log")" || { fail "open-split: sweep: $place: the shell log is unreadable"; return 1; }
  reply="$("$@" 2>&1)" || reply="failed: $reply"
  if [[ $reply != ok ]]; then fail "open-split: sweep: $place: the open answers ok: got $reply"; return 1; fi
  got="$(open_split_until framed python3 "$open_split_py" framed "$instance_log" "$offset" "$kind" "$id")" || status=$?
  case $status in
    0) ;;
    2) fail "open-split: sweep: $place: the frame reader failed: $got"; return 0 ;;
    *) fail "open-split: sweep: $place: the opened window's first frame is stamped within 10 s: got $got"; return 0 ;;
  esac
  got="$(open_split_until settled python3 "$open_split_py" settled "$instance_log" "$offset")" \
    || echo "open-split: sweep: place=$place settle=unread $got"
  python3 "$open_split_py" reading "$instance_log" "$offset" "$kind" "$id" "$place" first "-" "$open_split_out/$place.json" || true
}
open_split_sweep() {
  local plan sources line verb id rest kind reply got lines=() panes=()
  sources="$(ipc smoke pluginSources)" || { fail "open-split: sweep: the plugin sources are unreadable"; return 1; }
  plan="$(ipc shell listPlugins | python3 "$open_split_py" sweep "$open_split_tree" "$sources" "${open_split_floor[@]}")" \
    || { fail "open-split: sweep: discovery is incomplete"; return 1; }
  ok "open-split: sweep: discovery finds every measured place"
  # The plan is read whole first, so no command in a loop reads its lines.
  mapfile -t lines <<<"$plan"
  for line in "${lines[@]}"; do
    read -r verb id rest <<<"$line"
    case "$verb" in
      excluded|off) echo "open-split: sweep: $line" ;;
      enable)
        reply="$(ipc shell setPluginEnabled "$id" true 2>&1)" || reply="failed: $reply"
        [[ $reply == ok ]] || echo "open-split: sweep: enable $id refused: $reply"
        ;;
      pane) panes+=("$id") ;;
    esac
  done
  for line in "${lines[@]}"; do
    read -r verb kind id <<<"$line"
    [[ $verb == entry ]] || continue
    open_split_sweep_open "sweep-$kind-$id" "$kind" "$id" ipc shell summon "$kind" "$id" '{}' || continue
    reply="$(ipc shell hide "$kind" "$id" 2>&1)" || reply="failed: $reply"
    [[ $reply == ok ]] || echo "open-split: sweep: place=$kind/$id hide=$reply"
    got="$(open_split_until 0 ipc smoke pluginInstances "$kind" "$id")" || echo "open-split: sweep: place=$kind/$id close=unread $got"
  done
  (( ${#panes[@]} > 0 )) || return 0
  reply="$(ipc shell summon window vgs.system "{\"pane\":\"${panes[0]}\"}" 2>&1)" || reply="failed: $reply"
  if [[ $reply != ok ]]; then fail "open-split: sweep: System opens on ${panes[0]}: got $reply"; return 1; fi
  got="$(open_split_until "[\"${panes[0]}\"]" window_panes)" || echo "open-split: sweep: System did not mount ${panes[0]} $got"
  # System opened on the first pane; entering it again last mounts it as
  # the others are.
  for id in "${panes[@]:1}" "${panes[0]}"; do
    open_split_sweep_open "sweep-pane-$id" pane "$id" ipc smoke invokeInstance window vgs.system enterPane "$id" || true
  done
  ipc shell hide window vgs.system >/dev/null 2>&1 || true
}
# The sweep enables every bundled plugin, so its shell starts over the
# default set's stand-ins.
if default_set_world "$open_split_world" && open_split_shell sweep "$open_split_tree"; then
  open_split_sweep || true
fi

# Give later rows the stock configuration and the uninstrumented shell.
open_split_restore
