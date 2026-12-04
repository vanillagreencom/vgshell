# Sourced by scripts/sandbox-shots.sh.

scene_capture-notifications_ships() { ships_plugin vgs.capture vgs.notifications; }

# capture_notice_end STATE CAPTURE_FOUND NOTES_FOUND: the notification
# scene's teardown, run however the scene ended once its tools were
# swapped in. Capture stops over its confined tools before they leave
# PATH, then returns to CAPTURE_FOUND and Notifications to NOTES_FOUND.
capture_notice_end() { # STATE CAPTURE_FOUND NOTES_FOUND
  local tool result
  expect "Capture stops after its notification scene" ok ipc shell setPluginEnabled vgs.capture false
  expect_poll "Capture releases its notification scene workers" False record_exists vgs.capture
  if result="$(notes dismiss-all)"; then
    case $result in ok|none) ;; *) fail "dismissing scene notifications answered $result" ;; esac
  else
    fail "scene notifications could not close"
  fi
  expect "scene history is cleared" ok notes clear-history
  for tool in grim slurp tesseract wl-copy gpu-screen-recorder ffmpeg pw-dump; do
    rm -- "$shim/$tool"
    if [[ -e $1/shims/$tool ]]; then mv -- "$1/shims/$tool" "$shim/$tool"; fi
  done
  if [[ $3 == False ]]; then
    expect "Notifications returns to off after Capture's notification scene" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "the notification service ends after Capture's notification scene" False record_exists vgs.notifications
  fi
  capture_shot_return "$2"
}

# The toast lives in Layers, so the instance popup reader cannot find its
# menu. Read the Menu's own focus and selection before sending any keys.
capture_notice_menu() { # focus | index
  ipc smoke layerItems vgs.notifications Menu objectName,opened,surface.scope.activeFocus,currentIndex | py_reply 'import json,sys
menu=next((v for _, _, v in json.load(sys.stdin) if v["objectName"] == "notificationOverflowMenu"
           and v["opened"] and v.get("surface.scope.activeFocus")), None)
print("absent" if menu is None else "ready" if sys.argv[1] == "focus" else menu["currentIndex"])' "$1"
}

capture_notice_dismiss() { # EXPECTED_PILLS
  if [[ $1 != *'"Show"'* ]]; then
    click_item "$(material_ns vgs:layer)" vgs.notifications PillButton text Dismiss
    return
  fi
  click_item "$(material_ns vgs:layer)" vgs.notifications PillButton text "…" || return 1
  shots_baseline_safety expect_poll "the screenshot action menu holds the keys" ready capture_notice_menu focus
  [[ $(capture_notice_menu focus) == ready ]] && type_keys d || return 1
  # Show and Dismiss are the two entries. Typeahead selects Dismiss.
  shots_baseline_safety expect_poll "the screenshot action menu selects Dismiss" 1 capture_notice_menu index
  [[ $(capture_notice_menu index) == 1 ]] && type_keys -k Return
}

# The shipped Capture producer, with the existing confined tool fixture.
# --rev exports only product sources; this scene and its readers stay current.
scene_capture-notifications() { # MODE
  local mode="$1" real_grim state tool sequence index label program pair expected expected_pills path at result notify_before held_before capture_found notes_found
  local archived_diagnostic=false
  local -a labels=()
  # A standalone archive can reproduce the old one-shot sender. A baseline
  # pair checks the same live actions on both archived product trees.
  if [[ -n $rev && -z $baseline_side ]]; then archived_diagnostic=true; fi
  expected_pills="$(python3 -c 'import json,sys
schema = json.load(open(sys.argv[1]))["schema"]
pills = ["Open", "Edit"]
if "browser" not in schema:
    pills.append("Show")
print(json.dumps(pills + ["Dismiss"]))' "$tree/shell/plugins/vgs.capture/manifest.json")" || {
    fail "Capture's manifest schema is unreadable in its notification scene"
    return
  }
  state="$sandbox/capture-notifications-$mode"
  capture_found="$(capture_shot_state)" || capture_found="unreadable: $capture_found"
  capture_shot_known "$capture_found" || { fail "Capture's state is unreadable before its notification scene: $capture_found"; return; }
  notes_found="$(plugin_enabled vgs.notifications)" || notes_found="unreadable: $notes_found"
  [[ $notes_found == True || $notes_found == False ]] || { fail "vgs.notifications' enablement is unreadable before Capture's notification scene: $notes_found"; return; }
  real_grim="$(command -v grim)" || { fail "Capture's nested grim is missing"; return; }
  capture_shot_set "Capture stops before its notification fixture" Enabled vgs.capture false || { capture_shot_return "$capture_found"; return; }
  expect_poll "Capture releases its earlier workers" False record_exists vgs.capture
  mkdir -p -- "$state/shims"
  python3 - "$checkout/scripts/test-capture.py" "$state" "$real_grim" "$nested_socket" "$rt_dir" <<'PY'
import importlib.util,sys
source,state,grim,display,runtime=sys.argv[1:]
spec=importlib.util.spec_from_file_location("capture_fixture",source)
module=importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
module.plant(module.Path(state),{"real":{"grim":grim},"display":display,"runtime":runtime,"clipboardHold":True})
PY
  for tool in grim slurp tesseract wl-copy gpu-screen-recorder ffmpeg pw-dump; do
    if [[ -e $shim/$tool ]]; then mv -- "$shim/$tool" "$state/shims/$tool"; fi
    ln -s -- "$state/bin/$tool" "$shim/$tool"
  done
  source "$checkout/scripts/smoke/fixtures/capture/notifications.sh"
  capture_notice_tools "$state"
  capture_shot_set "notifications enable for Capture's live actions" Enabled vgs.notifications true || { capture_notice_end "$state" "$capture_found" "$notes_found"; return; }
  expect_poll "the notification service is built" True record_exists vgs.notifications
  capture_shot_set "Capture enables over its confined tools" Enabled vgs.capture true || { capture_notice_end "$state" "$capture_found" "$notes_found"; return; }
  expect_poll "Capture's fixture service is built" True record_exists vgs.capture
  for tool in viewer editor; do
    expect "Capture uses its $tool stand-in" ok ipc vgs.capture invoke setting "$(python3 -c 'import json,sys; print(json.dumps({"key":sys.argv[1],"value":sys.argv[2]}))' "$tool" "$capture_open/$tool %f")"
  done
  expect "Capture's editor receives the existing editor argument pattern" ok ipc vgs.capture invoke setting "$(python3 -c 'import json,sys; print(json.dumps({"key":"editor","value":sys.argv[1]+" --filename %f --output-filename %f"}))' "$capture_open/editor")"
  expect "capture notifications are not silenced" off notes silence off
  expect "capture notification sounds are off" off notes sound off
  capture_notice_monitor "$state/notification-bus.log"
  expect_poll "the private notification observer is ready" True capture_notice_monitor_ready
  expected='[]'
  for sequence in open-first edit-first; do
    result="$(notes dismiss-all)" || { fail "earlier fixture notifications could not close"; break; }
    case $result in ok|none) ;; *) fail "dismissing earlier fixture notifications answered $result"; break ;; esac
    expect "earlier fixture history clears" ok notes clear-history
    notify_before="$(capture_notice_notify_count)"
    held_before="$(capture_notice_held)"
    expect "the $sequence screenshot starts" ok ipc vgs.capture invoke screenshot ''
    expect_poll "the $sequence screenshot finishes" '"idle"' ipc smoke readInstance service vgs.capture phase
    capture_notice_has_pair() {
      local pair
      pair="$(capture_notice_pair)" || return
      [[ $pair != null ]] && echo True || echo False
    }
    expect_poll "the $sequence screenshot has a real key and id" True capture_notice_has_pair
    pair="$(capture_notice_pair)"
    capture_notice_id="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])[1])' "$pair")"
    expect_poll "$sequence accepts one producer Notify request" "$((notify_before + 1))" capture_notice_notify_count
    path="$(ipc smoke readInstance service vgs.capture lastPath | py_reply 'import json,sys; print(json.load(sys.stdin))')"
    at="$(card_centre "Screenshot saved")" || at=""
    [[ -n $at ]] || { fail "the Screenshot saved card is missing"; break; }
    # shellcheck disable=SC2086
    hover $at || fail "the pointer did not reach the screenshot card"
    expect_poll "the screenshot card is hovered" True card_hovered "Screenshot saved"
    expect_poll "the screenshot offers its actions" "$expected_pills" capture_notice_pills
    capture_notice_record "$SHOT_DIR/capture-notifications-$mode.jsonl" "$sequence-initial" "$pair" "$(capture_notice_pills)" "$(capture_notice_calls)"
    take_posed "capture-notifications-$mode-$sequence-initial"
    index=0
    if [[ $sequence == open-first ]]; then labels=(Open Open Edit Edit Open); else labels=(Edit Open Edit); fi
    for label in "${labels[@]}"; do
      index=$((index + 1))
      [[ $label != Edit ]] && program=viewer || program=editor
      expected="$(capture_notice_expect_call "$expected" "$program" "$path")"
      click_item "$(material_ns vgs:layer)" vgs.notifications PillButton text "$label" || { fail "the $label pill was not clicked"; break; }
      expect_poll "$sequence $index: exactly one ordered $label argv is delivered" "$expected" capture_notice_calls
      result="$(capture_notice_pair)"
      capture_notice_record "$SHOT_DIR/capture-notifications-$mode.jsonl" "$sequence-$index-$label" "$result" "$(capture_notice_pills)" "$(capture_notice_calls)"
      if [[ $archived_diagnostic == true ]]; then
        expect_poll "before failure: the first action loses that live key/id" null capture_notice_pair
        capture_notice_record "$SHOT_DIR/capture-notifications-$mode.jsonl" "$sequence-before-failure" "$(capture_notice_pair)" "$(capture_notice_pills)" "$(capture_notice_calls)"
        take_posed "capture-notifications-$mode-$sequence-after-first"
        printf 'capture-notifications: before-failure key-id=%s action=%s calls=%s\n' "$pair" "$label" "$(capture_notice_calls)"
        break
      fi
      expect "$sequence $index: the same key and real id remain" "$pair" capture_notice_pair
      expect "$sequence $index: no replacement Notify is sent" "$((notify_before + 1))" capture_notice_notify_count
      expect "$sequence $index: no close signal is emitted" 0 capture_notice_closed_count
      expect "$sequence $index: the notification remains held" "$((held_before + 1))" capture_notice_held
      expect "$sequence $index: the same actions remain" "$expected_pills" capture_notice_pills
      # A repeated click can draw identical pixels; ordered logs prove that
      # delivery. Capture the first action and each changed action pose.
      if [[ $index == 1 || $index == 3 || ( $sequence == edit-first && $index == 2 ) || $index == 5 ]]; then
        take_posed "capture-notifications-$mode-$sequence-$index-${label,,}"
      fi
    done
    if [[ $archived_diagnostic == false ]]; then
      capture_notice_dismiss "$expected_pills" || fail "Dismiss was not clicked"
      expect_poll "Dismiss removes the screenshot's live identity" null capture_notice_pair
      expect "Dismiss launches no viewer or editor" "$expected" capture_notice_calls
      expect_poll "Dismiss closes the original sender id once" 1 capture_notice_closed_count
      expect_poll "Dismiss releases the held notification" "$held_before" capture_notice_held
      expect_poll "Dismiss removes the rendered screenshot card" null capture_notice_pills
      capture_notice_record "$SHOT_DIR/capture-notifications-$mode.jsonl" "$sequence-dismissed" "$(capture_notice_pair)" "$(capture_notice_pills)" "$(capture_notice_calls)"
      take_posed "capture-notifications-$mode-$sequence-dismissed"
    fi
  done
  capture_notice_end "$state" "$capture_found" "$notes_found"
}
