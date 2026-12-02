# Sourced by scripts/sandbox-shots.sh.

scene_voice-setup_ships() { ships_plugin vgs.voice vgs.settings; }

# Voice's Set up as a first-time user meets it. A tree whose Voice requires
# voxtype and its bridge raises their requirement notice when the scene
# enables Voice without them; that notice closes with Not now before the
# shots. Without voxtype, Set up on
# the Settings window raises the core's requirement notice, which a stand-in
# bin/vgshell-pkg answers with pacman and paru, so voxtype's AUR package
# shows whatever the host runs; Escape closes it and drops the Set up it
# owed. Then a voxtype stand-in reports the speech model missing, Set up
# runs, the stand-in terminal runs `true` for the script (harness.sh's
# terminal_stand_in) and the run ends with code 0. A tree whose Voice names
# capability toasts is shot once the core toast for that end shows; one
# whose Voice names notify once Voice's card shows in vgs.notifications,
# which the scene enables with Silence off for it; an older one after a
# bounded wait. Voice's Settings page is shot without voxtype and once the
# stand-ins report the model installed and a systemctl stand-in the
# service enabled and running, scrolled so the Setup tab's sections are
# whole in view. A tree whose Voice dictates through the core
# (voice_dictates) has no Set up screen of its own: its setup entry's step
# raises the notice without voxtype and opens the core's dictation setup
# with it, over the smoke's voxtype stand-in, and its page reads Ready
# once that stand-in reports the model. A tree whose Voice hides its setup
# state without voxtype offers no step then: the Requirements section's
# Install all missing raises the notice, and the page draws no chip. A
# tree whose Voice puts its setup state in the Setup group is shot once
# the section draws its chip. Enablement, stand-ins and the package script
# are put back, and the Settings window is hidden again.
scene_voice-setup() { # MODE
  local voice_scene_failures="$failures"
  local voice_found settings_found notes_found=True silence_found=false pkg_real="$sandbox/voice-setup-vgshell-pkg.real" systemctl_saved="$sandbox/voice-setup-systemctl.saved" stood=() command before notifies=false missing_chip="Requirements missing" missing_press=voice_setup_press
  voice_setup_key=vgs.voice/setup
  if voice_dictates; then
    voice_setup_key=core/dictation-setup
    missing_chip="Setup needed"
  fi
  if tree_has shell/plugins/vgs.voice/VoiceLogic.js "hidden: true"; then
    missing_chip=none
    missing_press=voice_install_press
  fi
  voice_found="$(plugin_enabled vgs.voice)" || voice_found=unread
  settings_found="$(plugin_enabled vgs.settings)" || settings_found=unread
  [[ $voice_found == True || $voice_found == False ]] || fail "vgs.voice's enablement is unreadable before the Voice setup scene: $voice_found"
  [[ $settings_found == True || $settings_found == False ]] || fail "vgs.settings' enablement is unreadable before the Voice setup scene: $settings_found"
  if grep -qF '"notify"' "$tree/shell/plugins/vgs.voice/manifest.json"; then
    notifies=true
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

  "$missing_press" "the Voice setup dialog"
  expect_poll "voxtype's install raises Voice's notice" '"vgs.voice"' notice_plugin
  expect_poll "Voice's notice maps its surface" 1 layer_count vgs:notice
  expect_poll "Voice's notice holds the keyboard" true ipc smoke noticeFocused
  park_pointer
  voice_take "voice-setup-$1-dialog"
  type_keys -k Escape || fail "sending Escape to Voice's notice failed"
  expect_poll "Escape closes Voice's notice" 0 layer_count vgs:notice
  voice_setup_page "Voice's page without voxtype" "voice-setup-$1-page-missing" "$missing_chip"

  if voice_dictates; then
    voice_stand_ins
  else
    cat >"$shim/voxtype" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'status --follow --extended --format json') printf '{"state":"idle"}\n'; exec sleep infinity ;;
  'config get engine --json') printf '{"value":"parakeet"}\n' ;;
  'config get parakeet.model --json') printf '{"value":"parakeet-tdt-0.6b-v3"}\n' ;;
  'info models --json') printf '{"engines":{"parakeet":{"models":[{"name":"parakeet-tdt-0.6b-v3","installed":false,"downloadable":true,"download_arg":"parakeet-tdt-0.6b-v3"}],"default":"parakeet-tdt-0.6b-v3"}},"verified":true}\n' ;;
  'info engines --json') printf '[{"name":"parakeet","compiled":true,"active":true}]\n' ;;
esac
EOF
    chmod 755 "$shim/voxtype"
  fi
  rescan "the voxtype stand-in is scanned"
  expect_poll "Voice finds the voxtype stand-in" true ipc smoke readInstance service vgs.voice voxtypePresent
  if voice_dictates; then
    expect_poll "the core waits for the missing fixture model" "absent idle" voice_daemon
    expect_poll "Voice offers Set up while the model is missing" setup voice_setup_wanted
    voice_setup_page "Voice's page with Set up offered" "voice-setup-$1-page-needed" "Setup needed"
  fi
  terminal_stand_in
  capture_terminal_ready
  before="$(voice_setup_run)" || before=unread
  : >"$voice_model_installed"
  voice_setup_press "the Voice setup run"
  expect_poll "the Set up run ends with code 0" 0 voice_setup_code "$before"
  if grep -qF '"toasts"' "$tree/shell/plugins/vgs.voice/manifest.json"; then
    expect_poll "the finished Set up shows Voice's toast" 1 voice_setup_toasts
  elif [[ $notifies == true ]]; then
    expect_poll "the finished Set up shows Voice's notification" 1 voice_setup_cards
  elif voice_dictates; then
    # The run's end with code 0 starts the core's daemon again, and Voice
    # sends no message of its own.
    expect_poll "the core's daemon is ready after the Set up run" "ready idle" voice_daemon
  else
    # A tree from before the toast: a short bounded wait, 2 s, for the
    # page and the bar to settle after the run.
    for _ in $(seq 1 10); do [[ $(voice_setup_toasts) == 0 ]] || break; sleep 0.2; done
  fi
  park_pointer
  voice_take "voice-setup-$1-done"

  # The toast or the notification goes before the page's shot and the next
  # mode's dialog, so no shot holds it twice; the notification leaves the
  # History too, so no later shot shows it there.
  if [[ $notifies == true ]]; then
    expect "Voice's notification is dismissed" ok notes dismiss-all
    expect_poll "Voice's notification is gone after the Voice setup run" 0 on_screen
    expect "the history clears after the Voice setup run" ok notes clear-history
  elif ! voice_dictates; then
    expect_poll "Voice's toast is gone after the Voice setup run" 0 voice_setup_toasts
  fi
  # Ready: the stand-in reports its version and the model installed, and,
  # for a tree whose Voice probes a user unit, a systemctl stand-in, over
  # whichever the sandbox holds, the service enabled and running.
  if voice_dictates; then
    : >"$voice_model_installed"
    rescan "the ready stand-in is scanned"
    expect_poll "Voice reads its setup ready" none voice_setup_wanted
  else
    cat >"$shim/voxtype" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  '--version') printf 'voxtype 1.1.0\n' ;;
  'status --follow --extended --format json') printf '{"state":"idle"}\n'; exec sleep infinity ;;
  'config get engine --json') printf '{"value":"parakeet"}\n' ;;
  'config get parakeet.model --json') printf '{"value":"parakeet-tdt-0.6b-v3"}\n' ;;
  'info models --json') printf '{"engines":{"parakeet":{"models":[{"name":"parakeet-tdt-0.6b-v3","installed":true,"downloadable":true,"download_arg":"parakeet-tdt-0.6b-v3"}],"default":"parakeet-tdt-0.6b-v3"}},"verified":true}\n' ;;
  'info engines --json') printf '[{"name":"parakeet","compiled":true,"active":true}]\n' ;;
esac
EOF
    rm -f -- "$systemctl_saved"
    if [[ -e $shim/systemctl ]]; then mv -- "$shim/systemctl" "$systemctl_saved"; fi
    cat >"$shim/systemctl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  '--user is-enabled voxtype') printf 'enabled\n' ;;
  '--user is-active voxtype') printf 'active\n' ;;
esac
EOF
    chmod 755 "$shim/voxtype" "$shim/systemctl"
    rescan "the ready stand-ins are scanned"
    expect_poll "Voice reads its setup ready" False voice_setup_wanted
  fi
  voice_setup_page "Voice's page once set up" "voice-setup-$1-page-ready" "Ready"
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
  if ! voice_dictates; then
    rm -f -- "${shim:?}/systemctl"
    if [[ -e $systemctl_saved ]]; then mv -- "$systemctl_saved" "$shim/systemctl"; fi
  fi
  for command in "${stood[@]}"; do rm -f -- "${shim:?}/$command"; done
  cp -- "$pkg_real" "$repo/bin/vgshell-pkg.next" && mv -T -- "$repo/bin/vgshell-pkg.next" "$repo/bin/vgshell-pkg"
  rescan "the Voice setup scene's stand-ins are removed"
}

# voice_install_press LABEL: Install all missing pressed for Voice on the
# Settings window, through the manager's installRequirements as the
# Requirements section's button hands it on, then the window hidden.
voice_install_press() { # LABEL
  expect "$1: the Settings window opens" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "$1: the Settings window maps" 1 settings_count
  expect "$1: Install all missing is answered" ok ipc smoke invokeInstance "$settings_kind" vgs.settings installRequirements vgs.voice
  settings_close
}

voice_setup_requirement() { ipc shell listPlugins | py_reply 'import json,sys; print([r["state"] for p in json.load(sys.stdin)["plugins"] if p["id"] == "vgs.voice" for r in p["requirements"] if r["name"] == sys.argv[1]][0])' "$1"; }

voice_setup_toasts() { ipc shell lent | py_reply 'import json,sys; t=json.load(sys.stdin)["toasts"]; print(sum(r["plugin"] == "vgs.voice" for k in ("visible", "waiting") for r in t[k]))'; }

# Voice's cards in vgs.notifications' layer: the core sends Voice's
# message under its manifest name.
voice_setup_cards() { ipc smoke layerItems vgs.notifications NotificationCard app | py_reply 'import json,sys; print(sum(v["app"] == "Voice" for _, _, v in json.load(sys.stdin)))'; }

voice_setup_silence() { notes status | py_reply 'import json,sys; print(str(json.load(sys.stdin)["silence"]).lower())'; }
