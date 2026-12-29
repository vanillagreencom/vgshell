# Sourced by jarvis-selftest.sh only in the Skydive mode. One nested world,
# a fresh test application per turn and a single shared speaker monitor.
# shellcheck shell=bash

skydive_prepare() {
  local version
  version="$(python3 -I - "$plugin/artifacts.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["screenTask"]["version"])
PY
)" || stopped client-pin-unread
  local programs="$home/.local/share/vgshell/jarvis/screen/$version"
  install -d -m 700 -- "$programs" || stopped client-directory
  install -m 755 -- "$skydive_input/programs/"{freefall,freefall-rtc,freefall-wayland} "$programs/" ||
    stopped client-install
  # The client reads the sign-in in place through its own read-only bind.
  account_word+=("CODEX_HOME=$skydive_input/sign-in")
  skydive_fixture="$source_repo/scripts/fixtures/jarvis/skydive"
  # The compositor identifies a focused application through its desktop
  # entry. The Wayland app id comes from the fixture's Python filename.
  local applications="$home/.local/share/applications" app_id="${skydive_fixture##*/}-desk"
  install -d -m 700 -- "$applications" || stopped fixture-applications-directory
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Skydive test desktop' 'Exec=/usr/bin/python3' \
    "StartupWMClass=$app_id" 'NoDisplay=true' >"$applications/$app_id.desktop" || stopped fixture-desktop-entry
  python3 -I "$skydive_fixture.py" plan "${skydive_cases[@]}" >"$sandbox/plan" || stopped scenario-plan
  mkdir -p -- "$out" || stopped scenario-output
  [[ ! -e $out/results.jsonl && ! -L $out/results.jsonl ]] || stopped scenario-output-exists
}

skydive_stop() {
  local reply phase
  phase="$(ipc smoke readInstance service vgs.jarvis screenTask |
    py_reply 'import json,sys; print((json.load(sys.stdin) or {}).get("phase", "none"))')" || stopped stop-phase-unread
  printf '%s\n' "$(now_ms)" >"$case_dir/stop-at"
  reply="$(ipc vgs.jarvis invoke stop '')" || stopped stop-unread
  printf '%s\n' "$phase" >"$case_dir/stop-phase"
  printf '%s\n' "$reply" >"$case_dir/stop-reply"
}

skydive_turn() {
  local name="$1" number="$2" kind="$3" text="$4" case_dir="$sandbox/$1-$2"
  local request=none card="" approved=false stopped_task=false turn=waiting until
  local window_pid conversation trace="$sandbox/skydive-brain.jsonl" audit="$home/.local/state/vgshell/jarvis/audit"
  mkdir -- "$case_dir" || stopped scenario-directory
  spawn_display "$case_dir/window.log" "${shell_env[@]}" QT_QPA_PLATFORM=wayland -- \
    /usr/bin/python3 -I "$skydive_fixture-desk.py" "$name" "$case_dir" "$5" || stopped scenario-window
  window_pid=$spawn_pid
  if ! selftest_wait 10 ready skydive_ready "$case_dir"; then
    local path
    for path in "$case_dir/window.log" "$case_dir/events"; do
      [[ -s $path ]] || continue
      printf '%s\n' "--- ${path##*/}" >&2
      tail -n 25 -- "$path" >&2 || true
    done
    stopped window-not-ready "$name" "$number"
  fi
  if [[ $kind == tts ]]; then
    selftest_open tts "$text" "$wav" "$input_tail"
  else
    selftest_open type "$text"
  fi
  printf '%s\n' "$speech_end_ms" >"$case_dir/start"
  until=$((SECONDS + 300))
  while ((SECONDS < until)); do
    if [[ $stopped_task == false && -e $case_dir/stop ]]; then
      skydive_stop
      stopped_task=true
    fi
    turn="$(ipc smoke jarvisTrace | selftest_turn)" || stopped trace-unread
    [[ $turn != ended=* ]] || break
    if [[ $turn == confirming ]]; then
      card="$(ipc smoke jarvisProcess | python3 -I "$skydive_fixture.py" card "$name" "$case_dir")" ||
        stopped approval-unread
      if [[ $card == decline ]]; then
        ipc smoke invokeInstanceArgs service vgs.jarvis cancelApproval "$(cat -- "$case_dir/decline")" >/dev/null ||
          stopped approval-decline
      elif [[ $card == *:* && $approved == false ]]; then
        request="$card"
        selftest_confirm "$draw_ms" "$(now_ms)" "$request"
        if [[ $request == "${confirm_pressed:-}" ]]; then
          approved=true
          if [[ $name == stop-start ]]; then
            skydive_stop
            stopped_task=true
          fi
        fi
      fi
    fi
    sleep 0.1
  done
  [[ $turn == ended=idle || $turn == ended=listening ]] || stopped scenario-incomplete
  # The helper's exit precedes the final action row. Keep the window alive
  # for queued application events, and measure the last edit independently.
  sleep 1
  touch -- "$case_dir/finish" || stopped window-finish
  wait "$window_pid" || stopped window-failed
  ipc smoke jarvisTrace >"$case_dir/trace" || stopped trace-unread
  devices_speaker_sounds "$speaker_capture" >"$case_dir/sounds" || stopped speaker-unread
  python3 -I "$skydive_fixture.py" result "$case_dir" "$name" "$number" "$audit" "$trace" \
    >>"$out/results.jsonl" || stopped scenario-record
  last_turn="$turn"
  record_kind="$kind" record_value="$text"
  conversation="$(skydive_conversation)" || stopped turn-state-unread
  if [[ $conversation != ended ]]; then
    local reply
    reply="$(ipc vgs.jarvis invoke close '')" || stopped turn-close "$name" "$number"
    [[ $reply == ok ]] || stopped turn-close "$name" "$number" "$reply"
    selftest_wait 10 ended skydive_conversation || stopped turn-not-closed "$name" "$number"
  fi
}

skydive_conversation() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; print(json.load(sys.stdin)["status"]["detail"]["state"]["conversation"]["kind"])'
}

skydive_ready() {
  [[ -s $1/events ]] && python3 -I - "$1/events" <<'PY'
import json, sys
if json.loads(open(sys.argv[1]).readline())["kind"] == "ready":
    print("ready")
PY
}

skydive_turns() {
  local name number kind text length
  selftest_wait 10 ended skydive_conversation || stopped first-turn-not-closed
  while IFS=$'\t' read -r name number kind text length; do
    skydive_turn "$name" "$number" "$kind" "$text" "$length"
  done <"$sandbox/plan"
  turn="$last_turn"
}
