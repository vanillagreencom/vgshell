# Sourced by jarvis-selftest.sh only in the Skydive mode. One nested world,
# a fresh test application per turn and a single shared speaker monitor.
# Choose a non-Codex brain. Skydive sets CODEX_HOME to its own sign-in
# directory, overriding the directory that identifies a Codex brain.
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
  # Use the same effect table as the router, even for an action whose audit
  # row has no effect because it was refused.
  # loads: shell/plugins/vgs.jarvis/backend/Tools.js -- argument to the Node reader
  env -i "$selftest_node" - "$plugin/backend/Tools.js" >"$sandbox/read-tools.json" <<'JS' || stopped read-tools-unread
const { TABLE } = require(process.argv[2]);
const reads = Object.keys(TABLE).filter(id => TABLE[id].effect === "read");
if (!reads.length) process.exit(1);
console.log(JSON.stringify(reads));
JS
  # The compositor identifies a focused application through its desktop
  # entry. The Wayland app id comes from the fixture's Python filename.
  local applications="$home/.local/share/applications" app_id="${skydive_fixture##*/}-desk"
  install -d -m 700 -- "$applications" || stopped fixture-applications-directory
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Skydive test desktop' 'Exec=/usr/bin/python3' \
    "StartupWMClass=$app_id" 'NoDisplay=true' >"$applications/$app_id.desktop" || stopped fixture-desktop-entry
  python3 -I "$skydive_fixture.py" plan "${skydive_cases[@]}" >"$sandbox/plan" || stopped scenario-plan
  mkdir -p -- "$out" || stopped scenario-output
  [[ ! -e $out/results.jsonl && ! -L $out/results.jsonl ]] || stopped scenario-output-exists
  if grep -q $'^correction\t' -- "$sandbox/plan"; then
    [[ ! -e $out/correction.wav && ! -L $out/correction.wav ]] || stopped scenario-output-exists
    cp -- "$wav" "$out/correction.wav" || stopped correction-audio-record
  fi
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

# The turn can stop independently of the run. The parent still owns its
# window, the close of its conversation and the final record.
skydive_drive() (
  stopped() { printf '%s\n' "$1" >"$case_dir/cause"; exit 1; }
  local request=none card="" approved=false stopped_task=false turn=waiting until
  stat -c %s -- "$trace" >"$case_dir/brain-start" || stopped brain-trace-unread
  if [[ $kind == tts ]]; then
    selftest_open tts "$text" "$wav" "$input_tail"
  else
    selftest_open type "$text"
  fi
  printf '%s\n' "$speech_end_ms" >"$case_dir/start" || stopped start-clock-unread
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
  case "$turn" in
    ended=idle|ended=listening) return 0 ;;
    ended=error) stopped scenario-error ;;
    ended=down) stopped scenario-down ;;
    *) stopped scenario-timeout ;;
  esac
)

skydive_close() {
  local conversation reply
  conversation="$(skydive_conversation)" || return 1
  [[ $conversation != ended ]] || return 0
  reply="$(ipc vgs.jarvis invoke close '')" && [[ $reply == ok ]] &&
    selftest_wait 10 ended skydive_conversation
}

skydive_restart() {
  local reply
  reply="$(ipc shell setPluginEnabled vgs.jarvis false)" && [[ $reply == ok ]] || return 1
  selftest_wait 30 absent ipc smoke jarvisProcess || return 1
  reply="$(ipc shell setPluginEnabled vgs.jarvis true)" && [[ $reply == ok ]] || return 1
  [[ $(ipc smoke beginJarvisTrace "$bar") == ok ]] &&
    selftest_wait 120 applied daemon_applied && selftest_wait 120 ready widget_state &&
    selftest_wait 10 ended skydive_conversation
}

skydive_turn() {
  local name="$1" number="$2" kind="$3" text="$4" case_dir="$sandbox/$1-$2"
  local window_pid="" cause="" trace="$sandbox/skydive-brain.jsonl" audit="$home/.local/state/vgshell/jarvis/audit"
  mkdir -- "$case_dir" || stopped scenario-directory
  if ! selftest_wait 10 ended skydive_conversation; then
    cause=turn-not-closed
  elif spawn_display "$case_dir/window.log" "${shell_env[@]}" QT_QPA_PLATFORM=wayland -- \
      timeout --foreground --kill-after=2 350 /usr/bin/python3 -I "$skydive_fixture-desk.py" "$name" "$case_dir" "$5"; then
    window_pid=$spawn_pid
    if ! selftest_wait 10 ready skydive_ready "$case_dir"; then
      cause=window-not-ready
    elif skydive_drive >"$case_dir/drive.log" 2>&1; then
      # Keep receiving queued application input after Skydive's exit.
      sleep 1
    else
      cause=turn-drive
      if [[ -s $case_dir/cause ]]; then cause="$(<"$case_dir/cause")"; fi
    fi
  else
    cause=scenario-window
  fi

  if [[ -n $window_pid ]]; then
    touch -- "$case_dir/finish" || cause="${cause:-window-finish}"
    wait "$window_pid" || cause="${cause:-window-failed}"
  fi
  if [[ -z $cause ]]; then
    ipc smoke jarvisTrace >"$case_dir/trace" || cause=trace-unread
    devices_speaker_sounds "$speaker_capture" >"$case_dir/sounds" || cause=speaker-unread
  elif [[ -s $case_dir/start ]]; then
    # Take the same snapshot before close. A missing diagnostic cannot
    # replace the cause that stopped the turn.
    ipc smoke jarvisTrace >"$case_dir/trace" || true
  fi
  local restart=false
  if ! skydive_close; then
    cause="${cause:-turn-close}"
    restart=true
  fi
  if [[ -z $cause ]]; then
    python3 -I "$skydive_fixture.py" result "$case_dir" "$name" "$number" "$audit" "$trace" \
      "$sandbox/read-tools.json" "$brain_provider" >>"$out/results.jsonl" || cause=scenario-record
  fi
  if [[ -n $cause ]]; then
    python3 -I "$skydive_fixture.py" unmeasured "$case_dir" "$name" "$number" "$cause" "$trace" \
      >>"$out/results.jsonl" || stopped scenario-output
  fi
  if [[ $restart == true ]]; then
    ipc smoke jarvisTrace >/dev/null || stopped shell-unavailable
    skydive_restart || printf '%s\n' "selftest=turn-recovery-pending case=$name turn=$number" >&2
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
  while IFS=$'\t' read -r name number kind text length; do
    skydive_turn "$name" "$number" "$kind" "$text" "$length"
  done <"$sandbox/plan"
}
