# Sourced by scripts/sandbox-shots.sh.

scene_plugin-messages_ships() { ships_plugin vgs.clipboard vgs.lock vgs.notifications; }

scene_plugin-messages_setup() {
      # The clipboard's store needs the nested clipboard's tools, as the
      # clipboard scene does.
      command -v wl-copy >/dev/null && command -v wl-paste >/dev/null || fail "the plugin messages need wl-copy and wl-paste"
      lock_row_quiet
      for id in vgs.notifications vgs.clipboard; do
        expect "enabling $id for the plugin messages is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built for the plugin messages" True record_exists "$id"
      done
}

scene_plugin-messages_init() {
  # A plugin's message to the user, as the tree draws it: a core toast where
  # the tree ships shell/Core/Toasts.qml, else the system notification
  # vgs.notifications draws. The clipboard's paste failure is a message that
  # answers one key press, its unsaved history a lasting one, and the lock's
  # warning that the computer slept unlocked shows once the lock ends. Both
  # trees' vgs.clipboard has notice(title, message), which a tree with toasts
  # calls with two arguments and drops the third, and both trees' vgs.lock
  # has released(reason).
  messages_toasts=false
  [[ -f $tree/shell/Core/Toasts.qml ]] && messages_toasts=true
  return 0
}

messages_shown() {
  if "$messages_toasts"; then
    ipc shell lent | py_reply 'import json,sys; print(len(json.load(sys.stdin)["toasts"]["visible"]))'
  else
    notes status | py_reply 'import json,sys; print(json.load(sys.stdin)["onScreen"])'
  fi
}

messages_silence() { notes status | py_reply 'import json,sys; print(str(json.load(sys.stdin)["silence"]).lower())'; }

# messages_clear PLUGIN: a toast ends with its plugin's instance; a
# notification is dismissed, `none` when no card shows, and its History
# cleared.
messages_clear() { # PLUGIN
  local reply
  if "$messages_toasts"; then
    expect "disabling $1 ends its toasts" ok ipc shell setPluginEnabled "$1" false
    expect_poll "$1 is gone" False record_exists "$1"
    expect "enabling $1 again is allowed" ok ipc shell setPluginEnabled "$1" true
    expect_poll "$1 is built again" True record_exists "$1"
  else
    reply="$(notes dismiss-all)" || reply=unread
    [[ $reply == ok || $reply == none ]] || fail "dismissing the notifications answered $reply"
    expect "the history clears" ok notes clear-history
  fi
  expect_poll "no message is left on screen" 0 messages_shown
}

scene_plugin-messages() { # MODE
  local probe silence_found=false
  if ! "$messages_toasts"; then
    # The status function registers once the store is read, after the
    # plugin is built: 10 s at most, polled as expect_poll polls.
    for _ in $(seq 1 50); do
      silence_found="$(messages_silence)" || silence_found=unread
      [[ $silence_found == unread || $silence_found == empty ]] || break
      sleep 0.2
    done
    [[ $silence_found == true || $silence_found == false ]] || fail "Silence is unreadable before the plugin messages: $silence_found"
    [[ $silence_found == false ]] || expect "Silence goes off for the plugin messages" off notes silence off
  fi
  expect_poll "the clipboard history's store is ready" '"ready"' ipc smoke readInstance service vgs.clipboard store
  expect_poll "no message shows at first" 0 messages_shown
  local paste_failure='The entry is on the clipboard. Paste it with the key of the application.'
  if tree_has shell/plugins/vgs.clipboard/Service.qml '"Copied to the clipboard. Paste it in the app."'; then
    paste_failure='Copied to the clipboard. Paste it in the app.'
  fi
  expect "the clipboard's paste failure is sent" "" ipc smoke invokeInstanceArgs service vgs.clipboard notice \
    "{\"args\": [\"Paste failed\", \"$paste_failure\", true]}"
  expect_poll "the paste failure shows" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-transient"
  messages_clear vgs.clipboard
  expect_poll "the clipboard history's store is ready again" '"ready"' ipc smoke readInstance service vgs.clipboard store
  expect "the clipboard's unsaved history is sent" "" ipc smoke invokeInstanceArgs service vgs.clipboard notice \
    '{"args": ["Clipboard history is not saved", "The history file cannot be written.", false]}'
  expect_poll "the unsaved history shows" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-lasting"
  messages_clear vgs.clipboard
  expect_poll "the clipboard history's store is ready for the page reference" '"ready"' ipc smoke readInstance service vgs.clipboard store
  expect "the clipboard's message with a page reference is sent" "" ipc smoke invokeInstanceArgs service vgs.clipboard notice \
    '{"args": ["Clipboard history is off", "Turn it on in [Settings > Clipboard](page:vgs.clipboard).", false]}'
  expect_poll "the page reference message shows" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-page-reference"
  # A click on the card opens Settings on the page its link names, and the
  # card leaves.
  if ! "$messages_toasts"; then
    if point_item vgs:layer vgs.notifications NotificationCard summary "Clipboard history is off" >/dev/null; then
      ok "the pointer rests on the page reference card"
      take_posed "plugin-messages-$1-page-reference-hover"
    else
      fail "the page reference card never reported the pointer"
    fi
    click_item vgs:layer vgs.notifications NotificationCard summary "Clipboard history is off" 24 - || fail "the click on the page reference card failed"
    expect_poll "the page reference card opens Settings on the Clipboard page" '"vgs.clipboard"' settings_page
    expect_poll "the page reference card leaves" 0 messages_shown
    park_pointer
    take "plugin-messages-$1-page-reference-opened"
    settings_close
  fi
  messages_clear vgs.clipboard
  expect_poll "the clipboard history's store is ready for the file reference" '"ready"' ipc smoke readInstance service vgs.clipboard store
  expect "the clipboard's message with a file reference is sent" "" ipc smoke invokeInstanceArgs service vgs.clipboard notice \
    '{"args": ["Clipboard history is off", "Its setting is saved in [the shell settings file](file:vgshell%2Fshell.json).", false]}'
  expect_poll "the file reference message shows" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-file-reference"
  messages_clear vgs.clipboard
  probe="$(plugin_enabled acme.probe)" || probe=unreadable
  [[ $probe != True ]] || expect "disabling the probe fixture, which holds lock, is allowed" ok ipc shell setPluginEnabled acme.probe false
  expect "enabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock true
  expect_poll "vgs.lock is built" True record_exists vgs.lock
  expect "the lock answers ok" ok ipc vgs.lock invoke lock ''
  expect_poll "the lock is confirmed with the lock screen" '[true, true, true]' lock_core
  expect "a sleep the lock did not confirm is released" "" ipc smoke invokeInstanceArgs service vgs.lock released '{"args": ["timeout"]}'
  expect "no message shows over the lock screen" 0 messages_shown
  expect "the probe releases the lock" ok ipc smoke sessionUnlock
  expect_poll "the core holds no lock" '[false, false, true]' lock_core
  expect_poll "the warning shows once the lock ends" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-lock"
  messages_clear vgs.lock
  expect "disabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock false
  expect_poll "vgs.lock is gone" False record_exists vgs.lock
  [[ $probe != True ]] || expect "re-enabling the probe fixture is allowed" ok ipc shell setPluginEnabled acme.probe true
  [[ $silence_found != true ]] || expect "Silence goes back on after the plugin messages" on notes silence on
}
