# Real owners stop producing work in their idle state and resume with demand.
# State reads poll every 200 ms through expect_poll. The observations sample
# frame swaps, published readings and timer firings, with no latency ceiling.
# loads: scripts/smoke/fixtures/screensaver-ttfx -- the generated silent stand-in delegates its help to this fixture
set -euo pipefail

idle_work_counter() { # READER [ARG...]
  local reading
  reading="$("$@")" || return
  if [[ ! $reading =~ ^(0|[1-9][0-9]*)$ ]]; then
    printf 'idle-work: %s returned an unreadable counter [%s]\n' "$*" "$reading" >&2
    return 1
  fi
  printf '%s\n' "$reading"
}

idle_work_delta() { # BASELINE READER [ARG...]
  local before="$1" after
  shift
  after="$(idle_work_counter "$@")" || return
  printf '%s\n' "$((after - before))"
}

idle_work_quiet() { # SECONDS READER [ARG...]
  local duration="$1" before
  shift
  before="$(idle_work_counter "$@")" || return
  sleep "$duration" || return
  idle_work_delta "$before" "$@"
}

idle_work_advanced() { # BASELINE READER [ARG...]
  local delta
  delta="$(idle_work_delta "$@")" || return
  if (( delta > 0 )); then printf 'advanced\n'; else printf 'delta=%s\n' "$delta"; fi
}

idle_work_gallery_count() { ipc smoke windowFrameCount window vgs.gallery; }

idle_work_gallery_clipped() { # SECTION
  ipc smoke sectionSpan window vgs.gallery "$1" | py_reply 'import json,sys
top, bottom, scroll, height = json.load(sys.stdin)
print(scroll == 0 and height > 0 and bottom > top >= scroll + height)'
}

idle_work_gallery_scrollbar() {
  ipc smoke readMatchingDescendant window vgs.gallery ScrollBar needed true opacity
}

idle_work_gallery_phase() {
  local value
  value="$(ipc smoke popupRead idle-work-gallery phase)" || return
  if [[ ! $value =~ ^-?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$ ]]; then
    printf 'idle-work: unreadable Gallery phase [%s]\n' "$value" >&2
    return 1
  fi
  printf '%s\n' "$value"
}

idle_work_gallery_changed() { # BASELINE
  local phase
  phase="$(idle_work_gallery_phase)" || return
  if [[ $phase != "$1" ]]; then printf 'advanced\n'; else printf 'still\n'; fi
}

idle_work_gallery_clocks() {
  local observer="$sandbox/IdleWorkGalleryObserver.qml" clock side before
  cat >"$observer" <<'QML'
import QtQuick

QtObject {
    required property Item gallery
    required property var reader
    readonly property var viewport: reader.shownScrollAreas(gallery)[0]
    readonly property Item clip: {
        let item = viewport === undefined ? null : viewport.contentItem.parent;
        while (item !== null && !item.clip) item = item.parent;
        return item;
    }
    property Item target: null
    property string phasePath: ""
    readonly property var phase: target === null ? null : reader.propertyValue(target, phasePath)
    readonly property string position: {
        if (target === null || clip === null || !target.visible
                || target.width <= 0 || target.height <= 0 || !Number.isFinite(viewport.contentY)) return "absent";
        const at = target.mapToItem(clip, 0, 0);
        if (at.y + target.height <= 0) return "above";
        if (at.y >= clip.height) return "below";
        if (at.x >= 0 && at.x + target.width <= clip.width
                && at.y >= 0 && at.y + target.height <= clip.height) return "inside";
        return "partial";
    }

    function select(name) {
        const items = reader.descendants(gallery);
        const type = item => reader.typeName(item);
        const feedback = items.find(item => type(item) === "Section" && item.title === "Feedback");
        const barItem = items.find(item => type(item) === "BarItem" && item.spinning);
        const findSpinner = owner => owner === undefined ? null :
            reader.descendants(owner).find(item => type(item) === "Spinner" && item.visible) || null;
        const samples = {
            spinner: [findSpinner(feedback), "children.0.rotation"],
            progress: [items.find(item => type(item) === "ProgressBar" && item.indeterminate), "contentItem.children.0.x"],
            orb: [items.find(item => type(item) === "VoiceOrb" && item.active), "children.0.phase"],
            barSpinner: [findSpinner(barItem), "children.0.rotation"]
        };
        const sample = samples[name];
        target = null;
        phasePath = sample[1];
        target = sample[0] || null;
    }

    function scroll(position) {
        if (target === null || clip === null) return;
        const at = target.mapToItem(clip, 0, 0);
        const positions = { above: -target.height - 8, below: clip.height + 8, inside: (clip.height - target.height) / 2 };
        const offset = viewport.contentY + at.y - positions[position];
        viewport.contentY = Math.max(0, Math.min(viewport.contentHeight - viewport.height, offset));
    }
}
QML
  expect "the Gallery animation observer loads" ok ipc smoke popupLoad idle-work-gallery \
    "$observer" window vgs.gallery '{"gallery":"@instance","reader":"@reader"}'
  for clock in spinner progress orb barSpinner; do
    expect "the Gallery selects $clock" ok ipc smoke popupCallWith idle-work-gallery select "$clock"
    for side in below above; do
      expect "the Gallery scrolls $clock $side the clip" ok ipc smoke popupCallWith idle-work-gallery scroll "$side"
      expect_poll "$clock is fully $side the clip" "\"$side\"" ipc smoke popupRead idle-work-gallery position
      before="$(idle_work_gallery_phase)" || return
      sleep 0.2 || return
      expect "$clock holds its displayed phase $side the clip" "$before" idle_work_gallery_phase
      expect "the Gallery scrolls $clock into view from $side" ok ipc smoke popupCallWith idle-work-gallery scroll inside
      expect_poll "$clock fits in the clip from $side" '"inside"' ipc smoke popupRead idle-work-gallery position
      before="$(idle_work_gallery_phase)" || return
      expect_poll "$clock advances its displayed phase from $side" advanced idle_work_gallery_changed "$before"
    done
  done
  expect "the Gallery animation observer detaches" ok ipc smoke popupDrop idle-work-gallery
}

idle_work_gallery() {
  local before scrollbar_idle
  expect "the Gallery starts closed" 0 window_count "VGS Components"
  leak_plugin_setup vgs.gallery true
  expect "the Gallery opens" ok ipc shell summon window vgs.gallery '{}'
  expect_poll "the Gallery maps" 1 window_count "VGS Components"
  scrollbar_idle="$(ipc smoke themeValue scrollArea.idleOpacity)" || return
  ipc smoke scrollTo window vgs.gallery 0 >/dev/null
  expect_poll "the entire Feedback section with the spinner and indeterminate bar is clipped" True idle_work_gallery_clipped Feedback
  expect_poll "the entire Voice levels section with the orbs is clipped" True idle_work_gallery_clipped "Voice levels"
  expect_poll "the Gallery scrollbar finishes its fade at the top" "$scrollbar_idle" idle_work_gallery_scrollbar
  # Home read 16 swaps in the first two seconds after the Gallery mapped,
  # then zero. The harness bounds settlement by smoke_poll_bound_ms / 200
  # attempts, each with a passive half-second read.
  expect_poll "the Gallery finishes drawing its opening frames" 0 idle_work_quiet 0.5 idle_work_gallery_count
  expect "the Gallery queues no frames with its animations clipped" 0 idle_work_quiet 2 idle_work_gallery_count

  ipc smoke revealVoiceOrb window vgs.gallery 0 >/dev/null
  expect_poll "the first voice orb fits in the Gallery clip" True gallery_orb_in_view 0
  # Start after the scrollbar's fade so its frames cannot satisfy recovery.
  expect_poll "the Gallery scrollbar finishes its fade after the reveal" "$scrollbar_idle" idle_work_gallery_scrollbar
  before="$(idle_work_counter idle_work_gallery_count)" || return
  expect_poll "the Gallery queues frames again with a voice orb in view" advanced idle_work_advanced "$before" idle_work_gallery_count
  idle_work_gallery_clocks
  expect "the Gallery closes" ok ipc shell hide window vgs.gallery
  expect_poll "the Gallery unmaps" 0 window_count "VGS Components"
}

idle_work_sysmon_read() { ipc smoke readInstance service vgs.sysmon "$1"; }
idle_work_sysmon_count() {
  ipc smoke statusValues vgs.sysmon | py_reply 'import json,sys
print(json.load(sys.stdin).get("readings", {}).get("sampledAt", "unsampled"))'
}

idle_work_options() { # PLUGIN KEY...
  ipc shell listShellConfig | py_reply 'import json,sys
plugin, *keys = sys.argv[1:]
options = next((row for row in json.load(sys.stdin)["plugins"] if row["id"] == plugin), {})
print(json.dumps([options.get(key) for key in keys]))' "$@"
}

idle_work_set_options() { # PLUGIN PATCH_JSON
  user_config_write python3 -c 'import json,sys
path, plugin, patch = sys.argv[1:]
with open(path) as current:
    doc = json.load(current)
rows = doc.setdefault("plugins", [])
row = next((row for row in rows if row["id"] == plugin), None)
if row is None:
    row = {"id": plugin}
    rows.append(row)
row.update(json.loads(patch))
json.dump(doc, sys.stdout)' "$idle_work_config" "$1" "$2"
  expect "the shell reloads $1 settings" ok ipc shell reloadConfig
}

idle_work_sysmon_settings() { # SHOW_MEMORY SHOW_GPU
  idle_work_set_options vgs.sysmon "{\"showCpu\":false,\"showMemory\":$1,\"showGpu\":$2,\"refreshSeconds\":1}"
  expect_poll "the shell has applied the selected System Monitor readings" "[false, $1, $2, 1]" \
    idle_work_options vgs.sysmon showCpu showMemory showGpu refreshSeconds
}

idle_work_sysmon_has_sample() {
  local reading
  reading="$(idle_work_sysmon_count)" || return
  if [[ $reading =~ ^[1-9][0-9]*$ ]]; then printf 'sampled\n'; else printf '%s\n' "$reading"; fi
}

idle_work_sysmon() {
  local bar before
  bar="$(bar_key)" || return
  expect "the System Monitor panel starts closed" 0 ipc smoke pluginInstances panel vgs.sysmon
  idle_work_sysmon_settings true false
  leak_plugin_setup vgs.sysmon true
  expect "the System Monitor widget is placed" ok ipc shell setPluginPlaced vgs.sysmon true
  expect_poll "the selected memory reading shows the widget" true ipc smoke readInstance "$bar" vgs.sysmon visible
  expect_poll "the placed widget starts the poller" true idle_work_sysmon_read polling
  expect_poll "the service publishes a reading for the widget" sampled idle_work_sysmon_has_sample

  idle_work_sysmon_settings false false
  expect_poll "the placed widget with all readings hidden is invisible" false ipc smoke readInstance "$bar" vgs.sysmon visible
  expect_poll "the hidden widget releases all leases" 0 idle_work_sysmon_read leaseCount
  expect_poll "the hidden widget stops the poller" false idle_work_sysmon_read polling
  # Cross one full tick at the one-second interval this case sets.
  expect "the hidden widget publishes no new reading" 0 idle_work_quiet 1.2 idle_work_sysmon_count

  before="$(idle_work_counter idle_work_sysmon_count)" || return
  idle_work_sysmon_settings false true
  expect_poll "selecting only GPU data restarts the poller" true idle_work_sysmon_read polling
  expect_poll "the service publishes again with only GPU selected" advanced idle_work_advanced "$before" idle_work_sysmon_count

  idle_work_sysmon_settings true false
  expect_poll "the widget shows the memory reading again" true ipc smoke readInstance "$bar" vgs.sysmon visible
  expect "the System Monitor panel opens" ok ipc shell summon panel vgs.sysmon '{}'
  expect_poll "the panel acquires its own lease" true ipc smoke readInstance panel vgs.sysmon leased
  idle_work_sysmon_settings false false
  expect_poll "the widget is still placed and hidden while the panel is open" false ipc smoke readInstance "$bar" vgs.sysmon visible
  expect_poll "only the open panel keeps a lease while the widget is hidden" 1 idle_work_sysmon_read leaseCount
  before="$(idle_work_counter idle_work_sysmon_count)" || return
  expect_poll "the panel keeps readings coming with the widget hidden" advanced idle_work_advanced "$before" idle_work_sysmon_count
  expect "the System Monitor widget is removed" ok ipc shell setPluginPlaced vgs.sysmon false
  expect_poll "the widget instance is gone" absent ipc smoke readInstance "$bar" vgs.sysmon visible
  expect_poll "the open panel alone keeps its lease" 1 idle_work_sysmon_read leaseCount
  before="$(idle_work_counter idle_work_sysmon_count)" || return
  expect_poll "the service keeps publishing to the panel" advanced idle_work_advanced "$before" idle_work_sysmon_count
  expect "the System Monitor panel closes" ok ipc shell hide panel vgs.sysmon
  expect_poll "the System Monitor panel is gone" 0 ipc smoke pluginInstances panel vgs.sysmon
  expect_poll "removing the widget and closing the panel release all leases" 0 idle_work_sysmon_read leaseCount
  expect_poll "the poller stops without a widget or panel" false idle_work_sysmon_read polling
}

idle_work_screensaver_count() { ipc smoke popupRead idle-work-cover ticks; }

idle_work_screensaver_frames() {
  python3 "$idle_work_ttfx_dir/send.py" "$idle_work_ttfx_dir/frames" "$@"
}

idle_work_screensaver_text() { ipc smoke readDescendant "$1" vgs.screensaver QQuickText text; }

idle_work_screensaver_command() {
  if [[ ! -s $idle_work_ttfx_dir/argv ]]; then printf 'pending\n'; return; fi
  awk '/^--frame-rate$/ { getline; rate = $0 } END { print rate, $0 }' "$idle_work_ttfx_dir/argv"
}

idle_work_restore_ttfx() {
  [[ $idle_work_ttfx_installed == true ]] || return 0
  if [[ -e $idle_work_ttfx_dir/previous || -L $idle_work_ttfx_dir/previous ]]; then
    mv -T -- "$idle_work_ttfx_dir/previous" "$shim/ttfx" || return
  else
    rm -f -- "$shim/ttfx" || return
  fi
  idle_work_ttfx_installed=false
}

idle_work_restore() {
  local status=0 reply
  if [[ $idle_work_cover_started == true ]]; then
    ipc smoke popupDrop idle-work-cover >/dev/null || status=1
    if reply="$(ipc vgs.screensaver invoke stop '')" && [[ $reply == ok ]]; then
      idle_work_cover_started=false
    else
      fail "idle-work: the screensaver cover did not stop: ${reply:-unreadable}"
      status=1
    fi
  fi
  idle_work_restore_ttfx || status=1
  user_config_restore "$idle_work_saved" || status=1
  return "$status"
}

idle_work_screensaver() {
  local screen host before writer_pid
  screen="$(first_name)" || return
  host="cover:$screen"
  expect "the screensaver starts closed" 0 layer_count vgs:cover
  idle_work_ttfx_dir="$(mktemp -d "$sandbox/idle-work-ttfx.XXXXXX")" || return
  if [[ -e $shim/ttfx || -L $shim/ttfx ]]; then cp -a -- "$shim/ttfx" "$idle_work_ttfx_dir/previous"; fi
  mkfifo -- "$idle_work_ttfx_dir/frames"
  # Keep the FIFO open across separate writes, including silent intervals.
  printf '#!/usr/bin/env bash\nset -euo pipefail\ncase "${1:-}" in\n  --help) exec %q "$@" ;;\n  -i) exec 3<>%q; printf "%%s\\n" "$@" >%q; exec cat <&3 ;;\n  *) exit 2 ;;\nesac\n' \
    "$repo/scripts/smoke/fixtures/screensaver-ttfx" "$idle_work_ttfx_dir/frames" "$idle_work_ttfx_dir/argv" >"$idle_work_ttfx_dir/ttfx"
  chmod 755 "$idle_work_ttfx_dir/ttfx"
  idle_work_ttfx_installed=true
  mv -T -- "$idle_work_ttfx_dir/ttfx" "$shim/ttfx"

  cat >"$idle_work_ttfx_dir/send.py" <<'PY'
from pathlib import Path
import os
import sys
import time

fifo, *frames = sys.argv[1:]
fd = os.open(fifo, os.O_WRONLY | os.O_NONBLOCK)

def send(*frames):
    payload = b"".join(frame.encode() + b"\x1b8" for frame in frames)
    if os.write(fd, payload) != len(payload):
        raise OSError("incomplete Screensaver fixture write")

try:
    if frames and frames[0] == "--stream":
        stop = Path(frames[1])
        deadline = time.monotonic() + 60
        index = 0
        while not stop.exists():
            if time.monotonic() >= deadline:
                raise TimeoutError("Screensaver fixture stream was not released")
            send(f"stream-{index}")
            index += 1
            time.sleep(0.005)
        send("end-of-stream")
    else:
        send(*frames)
finally:
    os.close(fd)
PY

  cat >"$idle_work_ttfx_dir/CoverObserver.qml" <<'QML'
import QtQuick

QtObject {
    id: observer
    required property Item cover
    required property var reader
    readonly property var timer: {
        const matches = Array.from(cover.resources).filter(resource =>
            resource instanceof Timer && resource.repeat && resource.interval === 33);
        return matches.length === 1 ? matches[0] : null;
    }
    readonly property var line: reader.descendants(cover).find(item => item instanceof Text) || null
    readonly property bool attached: timer !== null && line !== null
    readonly property bool running: timer !== null && timer.running
    property int ticks: 0
    property real lastArrival: -1
    property bool displayedBetweenArrivals: false
    property bool streamed: false
    property bool displayedStale: false
    property Connections counting: Connections {
        target: observer.timer
        function onTriggered() { observer.ticks++; }
    }
    property Connections arrivals: Connections {
        target: observer.cover
        function onPendingFrameChanged() {
            if (!observer.cover.pendingFrame.startsWith("stream-")) return;
            const now = Date.now();
            const gap = now - observer.lastArrival;
            // Bracket a displayed update with two deliveries comfortably
            // inside one timer interval. A frame drawn after a stall or
            // after the writer stops cannot satisfy this witness.
            if (observer.timer !== null && observer.lastArrival >= 0 && gap >= 0
                    && gap * 3 <= observer.timer.interval * 2
                    && observer.displayedBetweenArrivals) observer.streamed = true;
            observer.lastArrival = now;
            observer.displayedBetweenArrivals = false;
        }
    }
    property Connections shownRows: Connections {
        target: observer.line
        function onTextChanged() {
            if (observer.line.text.startsWith("stream-")) observer.displayedBetweenArrivals = true;
            if (observer.line.text === "stale") observer.displayedStale = true;
        }
    }
}
QML

  idle_work_set_options vgs.screensaver '{"idleEnabled":false,"art":"","effect":"planted","frameRate":30}'
  expect_poll "the screensaver takes the manual 30 fps settings" '[false, "", "planted", 30]' \
    idle_work_options vgs.screensaver idleEnabled art effect frameRate
  rescan "the screensaver finds the sandbox effect producer"
  leak_plugin_setup vgs.screensaver true
  expect_poll "the screensaver service is built" True record_exists vgs.screensaver
  idle_work_cover_started=true
  expect "the screensaver opens the real cover" ok ipc vgs.screensaver invoke start ''
  expect_poll "the screensaver cover is shown" true ipc smoke readInstance "$host" vgs.screensaver shown
  expect_poll "the cover starts the silent effect at 30 fps" '30 planted' idle_work_screensaver_command
  expect "the observer loads on the cover" ok ipc smoke popupLoad idle-work-cover \
    "$idle_work_ttfx_dir/CoverObserver.qml" "$host" vgs.screensaver '{"cover":"@instance","reader":"@reader"}'
  expect "the observer finds the cover's 30 fps timer" true ipc smoke popupRead idle-work-cover attached
  expect "a shown cover with a silent producer does no frame-timer work" 0 idle_work_quiet 0.3 idle_work_screensaver_count
  before="$(idle_work_counter idle_work_screensaver_count)" || return
  idle_work_screensaver_frames '' ''
  sleep 0.3 || return
  expect "an empty parser group does no frame-timer work" 0 idle_work_delta "$before" idle_work_screensaver_count

  before="$(idle_work_counter idle_work_screensaver_count)" || return
  idle_work_screensaver_frames first
  expect_poll "new data restarts the real frame timer" advanced idle_work_advanced "$before" idle_work_screensaver_count
  expect_poll "the cover draws the arriving frame" '"first"' idle_work_screensaver_text "$host"
  expect_poll "the frame timer stops after draining" false ipc smoke popupRead idle-work-cover running

  before="$(idle_work_counter idle_work_screensaver_count)" || return
  spawn "$idle_work_ttfx_dir/writer.log" env -i PATH="$PATH" VGS_TEST_RUN=1 \
    python3 "$idle_work_ttfx_dir/send.py" "$idle_work_ttfx_dir/frames" --stream "$idle_work_ttfx_dir/stop"
  writer_pid="$spawn_pid"
  expect_poll "the frame timer fires during sustained input" advanced idle_work_advanced "$before" idle_work_screensaver_count
  expect_poll "the cover displays a frame between faster-than-30fps parser deliveries" true ipc smoke popupRead idle-work-cover streamed
  : >"$idle_work_ttfx_dir/stop"
  wait "$writer_pid" || return
  expect_poll "the cover draws the stream's final frame" '"end-of-stream"' idle_work_screensaver_text "$host"
  expect_poll "the timer stops after the stream drains" false ipc smoke popupRead idle-work-cover running

  before="$(idle_work_counter idle_work_screensaver_count)" || return
  idle_work_screensaver_frames stale newest
  expect_poll "the frame timer processes the burst" advanced idle_work_advanced "$before" idle_work_screensaver_count
  expect_poll "the cover draws the newest frame" '"newest"' idle_work_screensaver_text "$host"
  expect "the cover never displays the stale member of the burst" false ipc smoke popupRead idle-work-cover displayedStale
  expect_poll "the frame timer stops after the burst" false ipc smoke popupRead idle-work-cover running
  expect "the frame timer remains quiet after data runs out" 0 idle_work_quiet 0.3 idle_work_screensaver_count
  expect "the observer detaches" ok ipc smoke popupDrop idle-work-cover
  expect "the screensaver closes" ok ipc vgs.screensaver invoke stop ''
  expect_poll "the screensaver unmaps its cover" 0 layer_count vgs:cover
  local covers
  covers="$(layer_count vgs:cover)" || return
  [[ $covers == 0 ]] || return 1
  idle_work_cover_started=false
}

idle_work_config="$home/.config/vgshell/shell.json"
idle_work_saved="$(mktemp "$sandbox/idle-work-config.XXXXXX")"
cp -- "$idle_work_config" "$idle_work_saved"
idle_work_cover_started=false
idle_work_ttfx_installed=false
smoke_row_abandon=(idle_work_restore)
for idle_work_case in gallery sysmon screensaver; do
  "idle_work_$idle_work_case"
done
idle_work_restore
expect "the shell reloads the original idle-work configuration" ok ipc shell reloadConfig
expect_poll "the original idle-work configuration settles" true ipc smoke configSettled
smoke_row_abandon=()
