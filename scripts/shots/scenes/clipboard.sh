# Sourced by scripts/sandbox-shots.sh.

scene_clipboard_ships() { ships_plugin vgs.clipboard; }

scene_clipboard_setup() {
      # Copies on the nested instance's own clipboard: wl-copy runs with
      # the nested socket alone and keeps no stream of this run's.
      command -v wl-copy >/dev/null && command -v wl-paste >/dev/null || fail "the clipboard image needs wl-copy and wl-paste"
      nested_input_check wl-copy || exit 1
      clipboard_total() { ipc vgs.clipboard invoke rows '' | py_reply 'import json,sys; print(json.load(sys.stdin)["total"])'; }
      clipboard_copy() { "${shell_env[@]}" wl-copy "$@" >/dev/null 2>&1 </dev/null; }
      solid_png "$sandbox/shots-clipboard.png" 320 200 86 130 150 || fail "drawing the clipboard image's picture failed"
      expect "enabling the clipboard history for its image is allowed" ok ipc shell setPluginEnabled vgs.clipboard true
      expect_poll "the clipboard history is built for its image" True record_exists vgs.clipboard
      expect_poll "the clipboard history's store is ready" '"ready"' ipc smoke readInstance service vgs.clipboard store
      clipboard_before="$(clipboard_total)" || clipboard_before=0
      clipboard_copy "Meeting notes: ship the release on Friday"
      expect_poll "the first copy is recorded" "$((clipboard_before + 1))" clipboard_total
      "${shell_env[@]}" wl-copy --type image/png >/dev/null 2>&1 <"$sandbox/shots-clipboard.png"
      expect_poll "the picture is recorded" "$((clipboard_before + 2))" clipboard_total
      clipboard_copy "https://example.org/docs/getting-started"
      expect_poll "the link is recorded" "$((clipboard_before + 3))" clipboard_total
      clipboard_copy "ssh deploy@staging.example.org"
      expect_poll "the command line is recorded" "$((clipboard_before + 4))" clipboard_total
      clipboard_copy "$(printf 'function greet(name) {\n    return "Hello, " + name + "!";\n}\n\nconsole.log(greet("world"));')"
      expect_poll "the code is recorded" "$((clipboard_before + 5))" clipboard_total
      clipboard_pin="$(ipc vgs.clipboard invoke rows 'Meeting notes' | py_reply 'import json,sys; print(json.load(sys.stdin)["rows"][0]["id"])')" || fail "the entry to pin is unreadable"
      expect "the first copy is pinned" ok ipc vgs.clipboard invoke pin "$clipboard_pin"
}

# The clipboard history over the copies its setup made, the newest copy
# selected under the pinned one, with the pointer parked.
scene_clipboard() { # MODE
  expect "the clipboard history summons" ok ipc vgs.clipboard invoke toggle ''
  expect_poll "the clipboard history maps its overlay" 1 layer_count vgs:overlay
  expect_poll "the clipboard history holds the keyboard" true ipc smoke activeFocusIn overlay vgs.clipboard
  type_keys -k Down || fail "sending Down failed"
  expect_poll "Down selects the newest copy" 1 ipc smoke readInstance overlay vgs.clipboard current
  expect "the clipboard history root takes the focus" focused ipc smoke invokeInstance overlay vgs.clipboard focusInstance ""
  park_pointer
  take "clipboard-$1"
  type_keys -k Escape || fail "sending Escape failed"
  expect_poll "the clipboard history closes" 0 layer_count vgs:overlay
}
