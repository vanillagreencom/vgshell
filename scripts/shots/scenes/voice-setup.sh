# Sourced by scripts/sandbox-shots.sh.

scene_voice-setup_ships() { ships_plugin vgs.voice vgs.settings && tree_has shell/plugins/vgs.voice/manifest.json '"dictation"'; }

# Keep the same fixture for both pictures. A before tree asks the follower
# for extended JSON. It needs the phase and model in each line, which the
# fixture's status reader already emits for the one-shot extended query.
voice_scene_stand_ins() {
  voice_stand_ins
  if tree_has bin/vgshell-dictation 'status --follow --extended --format json'; then
    local fixture="$repo/scripts/smoke/fixtures/voxtype/voxtype"
    sed -e "s/'status --follow --format json')/'status --follow --extended --format json')/" \
        -e 's/state_json "$now" plain/state_json "$now" extended/' "$fixture" >"$sandbox/voice-shot-voxtype"
    sed -i "s|^\\. .*|. $(printf '%q' "$sandbox/voice-shot-voxtype")|" "$shim/voxtype"
  fi
}

# Voice's Set up as a first-time user meets it. A tree whose Voice requires
# voxtype and its bridge raises their requirement notice when the scene
# enables Voice without them; that notice closes with Not now before the
# shots. Without voxtype, Install on Settings raises the requirement
# notice, which a stand-in bin/vgshell-pkg answers with pacman and paru,
# so voxtype's AUR package
# shows whatever the host runs; Escape closes it and drops the Set up it
# owed. Then a voxtype stand-in reports the speech model missing, Set up
# runs, the stand-in terminal runs `true` for the script (harness.sh's
# terminal_stand_in) and the run ends with code 0. A tree whose Voice names
# capability toasts is shot once the core toast for that end shows; one
# whose Voice names notify once Voice's card shows in vgs.notifications,
# which the scene enables with Silence off for it; an older one after a
# bounded wait. The voxtype stand-in reports the model missing
# and then installed. The page shows Needs attention in full while work
# remains. The ready page drops the group, while a before tree retains its
# Done steps. Enablement, stand-ins
# and the package script are put back, and the Settings window is hidden again.
scene_voice-setup() { # MODE
  local voice_scene_failures="$failures"
  local voice_found settings_found notes_found=True silence_found=false pkg_real="$sandbox/voice-setup-vgshell-pkg.real" stood=() command before completion=daemon
  devices_ready voice-setup || return
  voice_setup_key=core/dictation-setup
  voice_found="$(plugin_enabled vgs.voice)" || voice_found=unread
  settings_found="$(plugin_enabled vgs.settings)" || settings_found=unread
  [[ $voice_found == True || $voice_found == False ]] || fail "vgs.voice's enablement is unreadable before the Voice setup scene: $voice_found"
  [[ $settings_found == True || $settings_found == False ]] || fail "vgs.settings' enablement is unreadable before the Voice setup scene: $settings_found"
  if grep -qF '"toasts"' "$tree/shell/plugins/vgs.voice/manifest.json"; then
    completion=toast
  elif grep -qF '"notify"' "$tree/shell/plugins/vgs.voice/manifest.json"; then
    completion=notification
    notes_found="$(plugin_enabled vgs.notifications)" || notes_found=unread
    [[ $notes_found == True || $notes_found == False ]] || fail "vgs.notifications' enablement is unreadable before the Voice setup scene: $notes_found"
    if [[ $notes_found == False ]]; then
      expect "enabling vgs.notifications for the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.notifications true
      expect_poll "vgs.notifications is built for the Voice setup scene" True record_exists vgs.notifications
    fi
    # The status function registers once the store is read, after the
    # plugin is built: 10 s at most, polled as expect_poll polls.
    for _ in $(seq 1 50); do
      silence_found="$(voice_setup_silence)" || silence_found=unread
      [[ $silence_found == unread || $silence_found == empty ]] || break
      sleep 0.2
    done
    [[ $silence_found == true || $silence_found == false ]] || fail "Silence is unreadable before the Voice setup scene: $silence_found"
    [[ $silence_found == false ]] || expect "Silence goes off for the Voice setup scene" off notes silence off
  fi
  # Voice's required commands but voxtype and its bridge stand in where the
  # shell finds none; a tree whose Voice requires those two raises their
  # notice on the enable, which closes before Set up.
  for command in wtype wl-copy; do
    [[ $(shell_resolves "$command") == none ]] || continue
    printf '#!/bin/sh\nexit 0\n' >"$shim/$command"
    chmod 755 "$shim/$command"
    stood+=("$command")
  done
  cp -- "$repo/bin/vgshell-pkg" "$pkg_real"
  pkg_stub '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[{"id":"aur","binary":"paru"}],"sources":[]}'
  voice_stand_ins_removed
  rm -f -- "${shim:?}/voxtype-audio-bridge"
  rescan "the Voice setup scene's commands are scanned"
  expect_poll "voxtype is missing for the Voice setup dialog" missing voice_setup_requirement voxtype
  if [[ $settings_found == False ]]; then
    expect "enabling vgs.settings for the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.settings true
    expect_poll "vgs.settings is built for the Voice setup scene" True record_exists vgs.settings
  fi
  expect "enabling vgs.voice without voxtype is allowed" ok ipc shell setPluginEnabled vgs.voice true
  expect_poll "vgs.voice is built without voxtype" True record_exists vgs.voice
  voice_enable_notice_closed "enabling Voice without voxtype"
  expect "no notice shows before Set up" null notice_shown

  voice_setup_press "the Voice setup dialog" Install
  expect_poll "voxtype's install raises Voice's notice" '"vgs.voice"' notice_plugin
  expect_poll "Voice's notice maps its surface" 1 layer_count vgs:notice
  expect_poll "Voice's notice holds the keyboard" true ipc smoke noticeFocused
  park_pointer
  voice_take "voice-setup-$1-dialog"
  type_keys -k Escape || fail "sending Escape to Voice's notice failed"
  expect_poll "Escape closes Voice's notice" 0 layer_count vgs:notice
  voice_setup_page "Voice's page without voxtype" "voice-setup-$1-page-missing" missing

  voice_scene_stand_ins
  voice_bridge_stand_in
  rescan "the voxtype stand-ins are scanned"
  expect_poll "Voice finds the voxtype stand-in" true ipc smoke readInstance service vgs.voice voxtypePresent
  expect_poll "the core waits for the missing fixture model" "absent idle" voice_daemon
  expect_poll "Voice offers Set up while the model is missing" setup voice_setup_wanted
  voice_setup_page "Voice's page with Set up offered" "voice-setup-$1-page-needed" needed
  terminal_stand_in
  capture_terminal_ready
  before="$(voice_setup_run)" || before=unread
  : >"$voice_model_installed"
  voice_setup_press "the Voice setup run"
  # The after capture must show a ready page even if the before tree could
  # not reach it.
  if [[ $baseline_side == after ]]; then local shots_baseline_assertions=false; fi
  expect_poll "the Set up run ends with code 0" 0 voice_setup_code "$before"
  if [[ $completion == toast ]]; then
    expect_poll "the finished Set up shows Voice's toast" 1 voice_setup_toasts
  elif [[ $completion == notification ]]; then
    expect_poll "the finished Set up shows Voice's notification" 1 voice_setup_cards
  else
    # The run's end with code 0 starts the core's daemon again, and Voice
    # sends no message of its own.
    expect_poll "the core's daemon is ready after the Set up run" "ready idle" voice_daemon
  fi
  park_pointer
  voice_take "voice-setup-$1-done"

  # The toast or the notification goes before the page's shot and the next
  # mode's dialog, so no shot holds it twice; the notification leaves the
  # History too, so no later shot shows it there.
  if [[ $completion == notification ]]; then
    expect "Voice's notification is dismissed" ok notes dismiss-all
    expect_poll "Voice's notification is gone after the Voice setup run" 0 on_screen
    expect "the history clears after the Voice setup run" ok notes clear-history
  elif [[ $completion == toast ]]; then
    expect_poll "Voice's toast is gone after the Voice setup run" 0 voice_setup_toasts
  fi
  : >"$voice_model_installed"
  rescan "the ready stand-in is scanned"
  expect_poll "Voice reads its setup ready" none voice_setup_wanted
  voice_setup_page "Voice's page once set up" "voice-setup-$1-page-ready" ready
  if [[ $voice_found == False ]]; then
    expect "disabling vgs.voice after the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.voice false
    expect_poll "vgs.voice is gone after the Voice setup scene" False record_exists vgs.voice
  fi
  if [[ $settings_found == False ]]; then
    expect "disabling vgs.settings after the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.settings false
    expect_poll "vgs.settings is gone after the Voice setup scene" False record_exists vgs.settings
  fi
  [[ $silence_found != true ]] || expect "Silence goes back on after the Voice setup scene" on notes silence on
  if [[ $notes_found == False ]]; then
    expect "disabling vgs.notifications after the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "vgs.notifications is gone after the Voice setup scene" False record_exists vgs.notifications
  fi
  voice_stand_ins_removed
  rm -f -- "${shim:?}/voxtype-audio-bridge"
  for command in "${stood[@]}"; do rm -f -- "${shim:?}/$command"; done
  cp -- "$pkg_real" "$repo/bin/vgshell-pkg.next" && mv -T -- "$repo/bin/vgshell-pkg.next" "$repo/bin/vgshell-pkg"
  rescan "the Voice setup scene's stand-ins are removed"
}

voice_setup_requirement() { ipc shell listPlugins | py_reply 'import json,sys; print([r["state"] for p in json.load(sys.stdin)["plugins"] if p["id"] == "vgs.voice" for r in p["requirements"] if r["name"] == sys.argv[1]][0])' "$1"; }

voice_setup_toasts() { ipc shell lent | py_reply 'import json,sys; t=json.load(sys.stdin)["toasts"]; print(sum(r["plugin"] == "vgs.voice" for k in ("visible", "waiting") for r in t[k]))'; }

# Voice's cards in vgs.notifications' layer: the core sends Voice's
# message under its manifest name.
voice_setup_cards() { ipc smoke layerItems vgs.notifications NotificationCard app | py_reply 'import json,sys; print(sum(v["app"] == "Voice" for _, _, v in json.load(sys.stdin)))'; }

voice_setup_silence() { notes status | py_reply 'import json,sys; print(str(json.load(sys.stdin)["silence"]).lower())'; }
