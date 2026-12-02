# Real owners stop producing work in their idle state and resume with demand.
# State reads poll every 200 ms through expect_poll. The observations sample
# frame swaps and published readings over intervals, with no latency ceiling.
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
  sleep "$duration"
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
  expect "the Gallery queues no frames with its animations clipped" 0 idle_work_quiet 0.5 idle_work_gallery_count

  ipc smoke revealVoiceOrb window vgs.gallery 0 >/dev/null
  expect_poll "the first voice orb fits in the Gallery clip" True gallery_orb_in_view 0
  # Start after the scrollbar's fade so its frames cannot satisfy recovery.
  expect_poll "the Gallery scrollbar finishes its fade after the reveal" "$scrollbar_idle" idle_work_gallery_scrollbar
  before="$(idle_work_counter idle_work_gallery_count)" || return
  expect_poll "the Gallery queues frames again with a voice orb in view" advanced idle_work_advanced "$before" idle_work_gallery_count
  expect "the Gallery closes" ok ipc shell hide window vgs.gallery
  expect_poll "the Gallery unmaps" 0 window_count "VGS Components"
}

idle_work_sysmon_read() { ipc smoke readInstance service vgs.sysmon "$1"; }
idle_work_sysmon_count() {
  ipc smoke statusValues vgs.sysmon | py_reply 'import json,sys
print(json.load(sys.stdin).get("readings", {}).get("sampledAt", "unsampled"))'
}

idle_work_sysmon_options() {
  ipc shell listShellConfig | py_reply 'import json,sys
options = next((row for row in json.load(sys.stdin)["plugins"] if row["id"] == "vgs.sysmon"), {})
print(json.dumps([options.get(key) for key in ("showCpu", "showMemory", "showGpu", "refreshSeconds")]))'
}

idle_work_sysmon_settings() { # SHOW_MEMORY SHOW_GPU
  user_config_write python3 -c 'import json,sys
path, memory, gpu = sys.argv[1:]
with open(path) as current:
    doc = json.load(current)
rows = doc.setdefault("plugins", [])
row = next((row for row in rows if row["id"] == "vgs.sysmon"), None)
if row is None:
    row = {"id": "vgs.sysmon"}
    rows.append(row)
row.update(showCpu=False, showMemory=memory == "true", showGpu=gpu == "true", refreshSeconds=1)
json.dump(doc, sys.stdout)' "$idle_work_config" "$1" "$2"
  expect "the shell reloads System Monitor settings" ok ipc shell reloadConfig
  expect_poll "the shell has applied the selected System Monitor readings" "[false, $1, $2, 1]" idle_work_sysmon_options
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
  expect "the reading stays unchanged without a widget or panel" 0 idle_work_quiet 1.2 idle_work_sysmon_count
}

idle_work_config="$home/.config/vgshell/shell.json"
idle_work_saved="$(mktemp "$sandbox/idle-work-config.XXXXXX")"
cp -- "$idle_work_config" "$idle_work_saved"
smoke_row_abandon=(user_config_restore "$idle_work_saved")
for idle_work_case in gallery sysmon; do
  "idle_work_$idle_work_case"
done
user_config_restore "$idle_work_saved"
expect "the shell reloads the original idle-work configuration" ok ipc shell reloadConfig
expect_poll "the original idle-work configuration settles" true ipc smoke configSettled
smoke_row_abandon=()
