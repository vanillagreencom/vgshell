# The clipboard history, vgs.clipboard: a first-party service and overlay.
# The harness's user file lists it in disabledPlugins, as it lists every
# first-party service; the row reads it disabled, enables it through the
# manager, which unlists it and writes no plugins row, reads it enabled and
# built, copies on the nested instance's own clipboard with the real
# wl-copy, and reads the history back
# through the plugin's IPC and the drawn rows through the probe. A first
# copy, a text copy and an image copy are recorded, a repeat moves to the
# front, and a copy made with `wl-copy --sensitive` is not recorded, read
# after a later copy is. An ordinary copy that takes the place of the second
# of two marked ones stays out, also for a new watcher that finds it, and an
# image's file goes with it. A burst of marked and ordinary copies with no
# pause reaches a watcher of the row's own once each and in order. The
# image is larger than the largest pipe the host allows, so its capture and
# its paste go through the real wl-copy while the copy's first transfer
# waits on the helper's stdin. A watcher ended by its PID is started again,
# and the copy after that is recorded. The store's directories and files
# are owner-only, and the overlay decodes the image entry's thumbnail from
# the file the store names by the entry's id. The plugin's key shows in the
# Key Hints window. SUPER+CTRL+V, typed on the nested seat, opens the
# history; typing filters the drawn rows; Enter pastes the selected entry
# into the window that had the keyboard: a window whose desktop entry is a
# terminal receives V with Ctrl and Shift, another application V with Ctrl
# alone, each after the window has the keyboard back from the overlay, read
# from the toplevel helper's keyboard, key and modifier log, and a window
# no desktop entry names receives no key and a notification shows. A
# change the service refuses shows one too. SUPER+C, SUPER+V and SUPER+X,
# typed on the nested seat, send what has the keyboard that action's own
# key: a terminal receives C with Ctrl and Shift for a copy, V with Ctrl
# and Shift for text paste, Ctrl alone for image paste, and none for a cut,
# an application a key with Ctrl for each, and the
# launcher's search field, a layer over that application, takes the paste,
# the copy of its selection and the cut, while the application under it
# receives no key; no press opens the history, and a press over a window
# no desktop entry names shows a notice. The notifications are
# vgs.notifications' cards, enabled for the row and disabled again at its
# end. Shift+Enter sends no key. Ctrl+P pins,
# Delete removes an image entry and its file, and Shift+Delete then Enter
# clears all but the pin. Disabling the plugin lists it in disabledPlugins
# again, as the row found it, and leaves no watcher among the shell's
# children.
# The control is one copy of the plugin with ten rules removed, each read
# by the assertion that holds it: a shortcut that opens nothing, a watcher
# whose lines are dropped, a filter the overlay does not send, a terminal
# sent the application's chord for an entry, for a copy and for a paste, a
# helper without the secret checks, a
# thumbnail whose URL names another directory, a refusal without its notice,
# and a service that starts no watcher again. The shortcuts' control is a
# paste key the row sends to the active window alone, as a sender that
# reads Hyprland's active window does: the application under the launcher
# receives it and the launcher's field stays empty. The open launcher puts
# Hyprland in the overlay capture submap, vgs:capture, where no bind of the
# default map runs, so the layer repeats the three binds there; that
# control is the generated layer with those lines taken out and loaded:
# SUPER+V then types its letter into the launcher's field and pastes nothing.
# Every clipboard program runs with the nested socket in its environment.
# One stand-in models the Ctrl+V clipboard-image route shared by Claude
# Code, Pi, Copilot CLI and Codex CLI (sources in ClipboardHistory.js). It
# reads the image bytes on that key, comparing them with this row's PNG;
# this proves the route, not a real CLI attachment or model call. The image
# control restores the former Ctrl+Shift+V rule. Text keeps today's key,
# so its control changes text to Ctrl+V rather than claiming today's text
# rule fails an unchanged requirement.
# `input:resolve_binds_by_sym` is on while the row types its key, since a
# bind resolves a virtual keyboard's key only by keysym, and the row puts
# the harness hyprland.lua
# back at its end.
# No latency is measured; each reading polls every 200 ms for up to 5 s,
# the watcher's return for up to 8 s, and a control that reads nothing
# happen reads it for 2 s, or for those 8 s where it waits for no watcher.
# loads: scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: shell/Hosts/Summon* -- a run-time load by a computed name
# loads: shell/Hosts/PluginSlot.qml shell/Hosts/ServiceHost.qml -- a startup file the row observes
# loads: scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan -- loads past the mutation process the row runs
set -euo pipefail

for clip_tool in wl-copy wl-paste; do
  command -v -- "$clip_tool" >/dev/null || { fail "clipboard: $clip_tool is unavailable"; return 0; }
done
clip_store="$home/.local/state/vgshell/clipboard"
clip_image="$sandbox/clipboard-image.png"
# A 640 by 640 opaque PNG of seeded noise, built here so the row ships no
# binary. The harness's solid_png does not serve: one colour compresses to
# a few kilobytes, and the row needs a file no pipe holds. The cat that
# wl-copy sends a copy with grows its pipe: read with F_GETPIPE_SZ on host
# cachy on 2026-10-04, GNU coreutils 9.11 grew it from 65,536 to 524,288
# bytes, and with a 256 by 256 image of the same noise the row passed
# without the helper's close. /proc/sys/fs/pipe-max-size is the largest
# pipe a user's process can ask for.
python3 - "$clip_image" <<'PY'
import random, struct, sys, zlib
def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
noise = random.Random(777)
rows = b"".join(b"\x00" + noise.randbytes(3 * 640) for _ in range(640))
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 640, 640, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows, 1)) + chunk(b"IEND", b"")
open(sys.argv[1], "wb").write(png)
PY
expect "the row's image is larger than the largest pipe" True python3 -c 'import os,sys; print(os.path.getsize(sys.argv[1]) > int(open("/proc/sys/fs/pipe-max-size").read()))' "$clip_image"

# clip_copy ARGS...: wl-copy on the nested clipboard. Its provider keeps no
# stream of the row's, so no reader waits on it.
clip_copy() { nested_input_check wl-copy || return 1; "${shell_env[@]}" wl-copy "$@" >/dev/null 2>&1 </dev/null; }
clip_copy_file() { nested_input_check wl-copy || return 1; "${shell_env[@]}" wl-copy --type "$1" >/dev/null 2>&1 <"$2"; }
# clip_copy_text TEXT: an ordinary copy handed over on stdin.
clip_copy_text() { nested_input_check wl-copy || return 1; printf '%s' "$1" | "${shell_env[@]}" wl-copy >/dev/null 2>&1; }
clip_copy_secret() { nested_input_check wl-copy || return 1; printf '%s' "$1" | "${shell_env[@]}" wl-copy --sensitive >/dev/null 2>&1; }
# clip_holds: the nested clipboard's text. clip_holds_image: `same` when its
# PNG bytes are the fixture's.
clip_holds() { nested_input_check wl-paste || return 1; "${shell_env[@]}" wl-paste --no-newline; }
clip_holds_image() { nested_input_check wl-paste || return 1; if "${shell_env[@]}" wl-paste --type image/png | cmp -s -- - "$clip_image"; then echo same; else echo differs; fi; }
clip_invoke() { ipc vgs.clipboard invoke "$1" "${2:-}"; }
# clip_labels [FILTER]: the history's rows for FILTER as the service
# answers them, each [type, label], pinned first.
clip_labels() { clip_invoke rows "${1:-}" | py_reply 'import json,sys; print(json.dumps([[r["type"], r["label"]] for r in json.load(sys.stdin)["rows"]]))'; }
clip_pins() { clip_invoke rows "" | py_reply 'import json,sys; print(json.dumps([r["label"] for r in json.load(sys.stdin)["rows"] if r["pinned"]]))'; }
clip_has() { clip_invoke rows "" | py_reply 'import json,sys; print(any(r["label"] == sys.argv[1] for r in json.load(sys.stdin)["rows"]))' "$1"; }
clip_count() { clip_invoke rows "" | py_reply 'import json,sys; print(json.load(sys.stdin)["total"])'; }
clip_first() { clip_invoke rows "" | py_reply 'import json,sys; print(json.load(sys.stdin)["rows"][0]["label"])'; }
clip_id() { clip_invoke rows "" | py_reply 'import json,sys; print(next(r["id"] for r in json.load(sys.stdin)["rows"] if r["label"] == sys.argv[1]))' "$1"; }
# clip_drawn: the labels of the rows the overlay draws, in order; clip_selected: the selected row's label.
clip_drawn() { ipc smoke itemValues overlay vgs.clipboard ContentRow text | py_reply 'import json,sys; print(json.dumps([r["text"] for r in json.load(sys.stdin)]))'; }
clip_drawn_count() { ipc smoke itemValues overlay vgs.clipboard ContentRow text | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
clip_selected() { ipc smoke itemValues overlay vgs.clipboard ContentRow text,highlighted | py_reply 'import json,sys; print(json.dumps([r["text"] for r in json.load(sys.stdin) if r["highlighted"]]))'; }
# clip_thumbs: the images the overlay draws from a file, each [path, status]
# once: the thumbnail of each image entry's row, and the preview while an
# image entry is selected.
clip_thumbs() { ipc smoke images overlay vgs.clipboard | py_reply 'import json,sys; print(json.dumps(sorted({(r[0], r[1]) for r in json.load(sys.stdin) if r[0] != ""})))'; }
clip_read() { ipc smoke readInstance "$1" vgs.clipboard "$2"; }
# clip_state: what the service says the clipboard holds: unread, open, held,
# marked or return. clip_watcher_read: `read` once the watcher has reported the
# clipboard it found, which the next copy is judged against.
clip_state() { clip_read service clipboard | py_reply 'import json,sys; print(json.load(sys.stdin)["holds"])'; }
clip_watcher_read() { clip_read service clipboard | py_reply 'import json,sys; print("unread" if json.load(sys.stdin)["holds"] == "unread" else "read")'; }
clip_lent() { ipc shell lent | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([sorted(s for s in d["shortcuts"] if s.startswith("vgs.clipboard")), [t for t in d["ipcTargets"] if t == "vgs.clipboard"]]))'; }
# clip_listed: whether the user file's disabledPlugins and its plugins name
# the plugin, as a JSON pair.
clip_listed() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(json.dumps(["vgs.clipboard" in d.get("disabledPlugins", []), any(r.get("id") == "vgs.clipboard" for r in d.get("plugins", []))]))' "$home/.config/vgshell/shell.json"; }
# clip_cards: how many cards from the plugin Notifications shows.
# clip_no_card_past N: `quiet` when their count stays at or under N for 2 s.
clip_cards() { plugin_cards Clipboard | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
clip_no_card_past() { local got; for _ in $(seq 1 10); do got="$(clip_cards)" || return 1; ((got <= $1)) || { echo "$got"; return 0; }; sleep 0.2; done; echo quiet; }
# An id no entry has.
clip_no_id="$(printf 'f%.0s' $(seq 1 64))"
clip_modes() { python3 -c 'import os,stat,sys; print(" ".join(oct(stat.S_IMODE(os.stat(p).st_mode))[2:] for p in sys.argv[1:]))' "$@"; }
clip_image_files() { python3 -c 'import os,sys; print(len(os.listdir(sys.argv[1])))' "$clip_store/images"; }
# clip_watcher_pids: the PIDs of the shell's own children that watch the
# clipboard, on one line. clip_watchers: how many they are.
# clip_watcher_returns: 1 once the service runs one watcher again. A real
# wait: the service starts an ended watcher again on its own 5 s timer, in
# the running shell, so the reading polls for 8 s.
# clip_end_watcher LABEL: the one watcher ended by its PID, never by name,
# and read gone; `clip_ended` holds that PID.
clip_watcher_pids() { ps -e -o pid=,ppid=,args= | python3 -c 'import sys; print(" ".join(w[0] for w in (l.split(None, 2) for l in sys.stdin) if len(w) == 3 and w[1] == sys.argv[1] and "wl-paste --watch" in w[2]))' "$shell_qs_pid"; }
clip_watchers() { local pids; pids="$(clip_watcher_pids)" || return 1; wc -w <<<"$pids"; }
clip_watcher_returns() { local got; for _ in $(seq 1 40); do got="$(clip_watchers)" || return 1; [[ $got != 1 ]] || break; sleep 0.2; done; echo "$got"; }
clip_end_watcher() {
  clip_ended="$(clip_watcher_pids)" || clip_ended=unread
  [[ $clip_ended =~ ^[0-9]+$ ]] || { fail "$1: the watcher's PID reads $clip_ended, not one PID"; return 1; }
  kill -TERM "$clip_ended" || { fail "$1: ending the watcher, PID $clip_ended, failed"; return 1; }
  expect_poll "$1: the ended watcher leaves none" 0 clip_watchers
}
clip_key() { type_keys -M logo -M ctrl -k v -m ctrl -m logo; }
clip_focused() { expect_poll "${1:-the clipboard history holds the keyboard}" true ipc smoke activeFocusIn overlay vgs.clipboard; }
# clip_open LABEL: the history opened by its key and holding the keyboard.
clip_open() {
  clip_key || fail "$1: typing SUPER+CTRL+V failed"
  expect_poll "$1: SUPER+CTRL+V opens the clipboard history" 1 layer_count vgs:overlay
  clip_focused "$1: the open history holds the keyboard"
}
# clip_keys_of LOG FROM: what the window of LOG received after line FROM,
# in order, as a JSON list: `enter` and `leave` as the keyboard comes and
# goes, and for each key press the depressed modifier mask it arrived with:
# Hyprland sends the mask its send-shortcut dispatch names, 1 for Shift, 4
# for Ctrl and 5 for both. FROM is read while the overlay has the keyboard,
# so `enter` before a mask says the key came after the overlay gave the
# keyboard back. clip_lines LOG: the lines LOG holds.
# clip_no_key LOG FROM: `none` when the window of LOG receives no key press
# after line FROM for 2 s.
clip_lines() { python3 -c 'import sys; print(sum(1 for _ in open(sys.argv[1])))' "$1"; }
clip_keys_of() {
  python3 -c 'import json,sys
mask, out = 0, []
for line in list(open(sys.argv[1]))[int(sys.argv[2]):]:
    words = line.split()
    if words[:1] == ["modifiers"]: mask = int(words[1])
    elif words[:1] == ["keyboard"]: out.append(words[1])
    elif words[:1] == ["key"] and words[2] == "pressed": out.append(mask)
print(json.dumps(out))' "$1" "$2"
}
# clip_presses_of LOG FROM: the masks of clip_keys_of alone, for a window
# whose keyboard comes and goes while a layer is open over it.
# clip_chords_of LOG FROM: each key press of clip_keys_of as [mask, code],
# the code being the key's evdev code in the nested seat's us keymap: 46
# for C and 47 for V.
clip_chords_of() {
  python3 -c 'import json,sys
mask, out = 0, []
for line in list(open(sys.argv[1]))[int(sys.argv[2]):]:
    words = line.split()
    if words[:1] == ["modifiers"]: mask = int(words[1])
    elif words[:1] == ["key"] and words[2] == "pressed": out.append([mask, int(words[1])])
print(json.dumps(out))' "$1" "$2"
}
clip_presses_of() { clip_keys_of "$1" "$2" | py_reply 'import json,sys; print(json.dumps([k for k in json.load(sys.stdin) if isinstance(k, int)]))'; }
clip_no_key() { local got; for _ in $(seq 1 10); do got="$(clip_keys_of "$1" "$2")" || return 1; [[ $got != *[0-9]* ]] || { echo "$got"; return 0; }; sleep 0.2; done; echo none; }
# clip_press KEY: SUPER+KEY typed on the nested seat, the default key of the
# copy (c), paste (v) and cut (x) shortcuts.
clip_press() { type_keys -M logo -k "$1" -m logo; }
# clip_window LOG APP_ID TITLE: the toplevel helper mapped with the keyboard.
clip_window() {
  open_toplevel "$1" "$2" "$3" || { fail "the helper window $2 maps"; return 1; }
  expect_poll "the helper window $2 has the keyboard" "[\"$2\", \"$3\"]" active_window
}
# clip_entry ID NAME CATEGORIES: a desktop entry that names the helper
# window's class, which the core reads its kind from.
clip_entry() { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nStartupWMClass=%s\nCategories=%s\nNoDisplay=%s\n' "$2" "${4:-true}" "$1" "$3" "${5:-false}" >"$home/.local/share/applications/$1.desktop"; }

mkdir -p "$home/.local/share/applications"
clip_entry smoke.clipboard-terminal "Clipboard terminal" "System;TerminalEmulator;"
clip_entry smoke.clipboard-app "Clipboard application" "Utility;"
clip_entry smoke.clipboard-hidden "Clipboard dialog" "Utility;" true true
cp -- "$sandbox/toplevel" "$sandbox/clipboard-custom-terminal"
clip_entry smoke.clipboard-executable "Custom terminal" "System;TerminalEmulator;" "$sandbox/clipboard-custom-terminal"

# Reuse the harness's Wayland window and key log for the native image
# reader. It runs only under spawn_display with the nested environment.
python3 - "$repo/scripts/smoke/toplevel/toplevel.c" "$sandbox/clipboard-cli.c" <<'PY'
from pathlib import Path
import sys
text = Path(sys.argv[1]).read_text()
changes = [
    ('static void on_key(void *data,', 'static uint32_t clip_modifiers;\n\nstatic void on_key(void *data,'),
    ('    printf("modifiers %u\\n", depressed);', '    clip_modifiers = depressed;\n    printf("modifiers %u\\n", depressed);'),
    ('    printf("key %u %s\\n", key, state == WL_KEYBOARD_KEY_STATE_PRESSED ? "pressed" : "released");', r'''
    if (key == 47 && state == WL_KEYBOARD_KEY_STATE_PRESSED && clip_modifiers == 4) {
        FILE *copy = popen("wl-paste --type image/png", "r");
        FILE *fixture = fopen(getenv("CLIPBOARD_IMAGE"), "rb");
        int same = copy != NULL && fixture != NULL, byte;
        if (copy != NULL && fixture != NULL) {
            while ((byte = fgetc(copy)) != EOF) {
                if (byte != fgetc(fixture)) same = 0;
            }
            if (fgetc(fixture) != EOF) same = 0;
        }
        if (copy != NULL && pclose(copy) != 0) same = 0;
        if (fixture != NULL) fclose(fixture);
        printf("image-paste %s\n", same ? "same" : "different");
    }
    printf("key %u %s\n", key, state == WL_KEYBOARD_KEY_STATE_PRESSED ? "pressed" : "released");'''),
]
for before, after in changes:
    assert text.count(before) == 1, before
    text = text.replace(before, after)
Path(sys.argv[2]).write_text(text)
PY
build_helper clipboard-cli clipboard-cli "$sandbox/clipboard-cli.c" "$repo/scripts/smoke/toplevel/xdg-shell.xml"
clip_cli_image() { python3 -c 'import sys; print("same" if "image-paste same\n" in list(open(sys.argv[1]))[int(sys.argv[2]):] else "absent")' "$1" "$2"; }
clip_paste_contract() { local got; got="$(clip_chords_of "$1" "$2")" || return 1; if [[ $got == "$3" ]]; then echo pass; else echo rejected; fi; }
hypr_lua_save clipboard
printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true } })' >>"$home/.config/hypr/hyprland.lua"
expect "the nested instance reloads with typed keys reaching binds" ok hypr reload config-only

expect "the harness's disabled list names the clipboard history" '[true, false]' clip_listed
expect "the clipboard history starts disabled" False plugin_enabled vgs.clipboard
notes_on "clipboard"
expect "enabling the clipboard history is allowed" ok ipc shell setPluginEnabled vgs.clipboard true
expect_poll "enabling unlisted the id and wrote no plugins row" '[false, false]' clip_listed
expect_poll "the clipboard history is enabled" True plugin_enabled vgs.clipboard
expect_poll "the clipboard service is built" True record_exists vgs.clipboard
expect_poll "the service registered its shortcuts and IPC target" '[["vgs.clipboard:copy", "vgs.clipboard:cut", "vgs.clipboard:paste", "vgs.clipboard:toggle"], ["vgs.clipboard"]]' clip_lent
expect_poll "the store is ready" '"ready"' clip_read service store
expect_poll "the service runs one watcher" 1 clip_watchers
expect_poll "the watcher has reported the clipboard it found" read clip_watcher_read
clip_copy "smoke first copy"
expect_poll "the first copy is recorded" '[["text", "smoke first copy"]]' clip_labels

# The watcher ends while it is wanted: the service starts it again, and the
# new watcher records the copies below.
expected_errors+=('clipboard: watcher ended, started again in 5000 ms')
if clip_end_watcher "restart"; then
  expect "the service starts the watcher again" 1 clip_watcher_returns
  expect "the new watcher is another process" True python3 -c 'import sys; print(sys.argv[1] != sys.argv[2] and sys.argv[2].isdigit())' "$clip_ended" "$(clip_watcher_pids)"
  expect_poll "the new watcher has reported the clipboard it found" read clip_watcher_read
fi

# Text, an image, a repeat and a secret.
clip_copy "Smoke Alpha one"
expect_poll "a text copy is recorded first" '[["text", "Smoke Alpha one"], ["text", "smoke first copy"]]' clip_labels
clip_copy_file image/png "$clip_image"
expect_poll "an image copy is recorded" '[["image", "PNG image"], ["text", "Smoke Alpha one"], ["text", "smoke first copy"]]' clip_labels
clip_copy "smoke beta two"
expect_poll "a second text copy is recorded" True clip_has "smoke beta two"
clip_copy "Smoke Alpha one"
expect_poll "a repeat moves its entry to the front and adds none" '[["text", "Smoke Alpha one"], ["text", "smoke beta two"], ["image", "PNG image"], ["text", "smoke first copy"]]' clip_labels
clip_copy_secret "smoke secret zeta"
expect_poll "the secret is on the nested clipboard" "smoke secret zeta" clip_holds
clip_copy "smoke after secret"
expect_poll "the copy after the secret is recorded" True clip_has "smoke after secret"
expect "a copy marked sensitive is not recorded" False clip_has "smoke secret zeta"
expect "the history holds five entries" 5 clip_count
clip_png="$(python3 -c 'import os,sys; print(os.path.join(sys.argv[1], "images", os.listdir(os.path.join(sys.argv[1], "images"))[0]))' "$clip_store")" || fail "the image file is unreadable"
expect_poll "the saved history names the last copy" True python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["entries"][0]["text"] == "smoke after secret")' "$clip_store/history.json"
expect "the store's directories and files are owner-only" "700 700 600 600" clip_modes "$clip_store" "$clip_store/images" "$clip_store/history.json" "$clip_png"
expect "the image file holds the copied bytes" same bash -c 'cmp -s -- "$1" "$2" && echo same' _ "$clip_png" "$clip_image"

# Copies that stay out. clip_put_back LABEL CMD...: CMD makes an ordinary
# copy in the place of the second of two marked ones, as an application that
# puts an earlier copy back does. The entry already first in the history is
# copied before and after, so the entries and their order stay as they are.
clip_settle() { clip_copy "smoke after secret"; expect_poll "$1: a recorded copy is on the clipboard" open clip_state; }
clip_put_back() {
  local label="$1"; shift
  clip_settle "$label"
  clip_copy_secret "smoke marked one"
  expect_poll "$label: a marked copy stays out" marked clip_state
  clip_copy_secret "smoke marked two"
  expect_poll "$label: a marked copy in its place opens the window" return clip_state
  "$@"
  expect_poll "$label: the copy put back stays out" held clip_state
}
clip_put_back "put back text" clip_copy_text "smoke put back"
expect "the copy put back is not recorded" False clip_has "smoke put back"
if clip_end_watcher "put back text"; then
  expect "the service starts the watcher again over the copy put back" 1 clip_watcher_returns
  expect_poll "the new watcher leaves the copy it finds out" held clip_state
  expect "the copy the new watcher found is not recorded" False clip_has "smoke put back"
fi
clip_copy "smoke next"
expect_poll "the next ordinary copy is recorded" True clip_has "smoke next"
expect "the next copy's entry is deleted" ok clip_invoke delete "$(clip_id "smoke next")"
printf '\211PNG\r\n\032\nheld' >"$sandbox/clipboard-held.png"
clip_put_back "put back image" clip_copy_file image/png "$sandbox/clipboard-held.png"
expect_poll "the image put back leaves no file" 1 clip_image_files
clip_settle "burst"
clip_burst="$sandbox/clipboard-burst.log"
clip_burst_states() { python3 -c 'import sys; print(" ".join(line.strip() for line in open(sys.argv[1]) if line.strip() != "nil"))' "$clip_burst"; }
if spawn_display "$clip_burst" "${shell_env[@]}" -- wl-paste --watch sh -c 'cat >/dev/null; printf "%s\n" "$CLIPBOARD_STATE"'; then
  clip_burst_pid="$spawn_pid"
  clip_burst_want=data
  expect_poll "the burst's watcher reports the copy it finds" "$clip_burst_want" clip_burst_states
  for _ in $(seq 1 20); do
    clip_copy_secret "smoke burst secret"
    clip_copy "smoke after secret"
    clip_burst_want+=" sensitive data"
  done
  expect_poll "each copy of the burst is reported once and in order" "$clip_burst_want" clip_burst_states
  kill -TERM "$clip_burst_pid" || fail "ending the burst's watcher, PID $clip_burst_pid, failed"
  wait "$clip_burst_pid" 2>/dev/null || true
else
  fail "the burst's watcher starts"
fi
# Two entries copied in turn show that the service has handled the burst and
# leave the entries in the order they had.
clip_copy "Smoke Alpha one"
expect_poll "the service took a copy after the burst" "Smoke Alpha one" clip_first
clip_copy "smoke after secret"
expect_poll "the entries are in the order they had" "smoke after secret" clip_first
expect "no marked copy of the burst is recorded" False clip_has "smoke burst secret"
expect "the history holds its five entries" 5 clip_count

# The key shows in the Key Hints window.
clip_hints_before="$(plugin_enabled vgs.keyhints)" || clip_hints_before=unread
clip_hint() { ipc smoke itemValues window vgs.keyhints BindField pluginId,bind | py_reply 'import json,sys; print(json.dumps([[r["bind"]["shortcut"], r["bind"]["key"]] for r in json.load(sys.stdin) if r["pluginId"] == "vgs.clipboard"]))'; }
expect "enabling Key Hints is allowed" ok ipc shell setPluginEnabled vgs.keyhints true
expect_poll "the Key Hints service is built" True record_exists vgs.keyhints
expect "Key Hints is summoned" ok ipc shell summon window vgs.keyhints '{}'
expect_poll "the Key Hints window lists the clipboard keys" '[["toggle", "SUPER+CTRL+V"], ["copy", "SUPER+C"], ["paste", "SUPER+V"], ["cut", "SUPER+X"]]' clip_hint
expect "Key Hints is hidden" ok ipc shell hide window vgs.keyhints
if [[ $clip_hints_before != True ]]; then expect "Key Hints is disabled again" ok ipc shell setPluginEnabled vgs.keyhints false; fi

# A terminal: the key opens the history, typing filters it, Enter pastes.
if clip_window "$sandbox/clipboard-terminal.log" smoke.clipboard-terminal "Clipboard terminal"; then
  clip_terminal_pid="$toplevel_pid"
  expect "a closed history holds no surface" 0 layer_count vgs:overlay
  clip_open "terminal"
  expect_poll "the history draws its entries, newest first" '["smoke after secret", "Smoke Alpha one", "smoke beta two", "PNG image", "smoke first copy"]' clip_drawn
  expect "the first entry is selected" '["smoke after secret"]' clip_selected
  expect_poll "the image entry's thumbnail is decoded from the file the store names by its id" "[[\"$clip_png\", \"ready\"]]" clip_thumbs
  type_keys "ALPHA" || fail "typing the filter failed"
  expect_poll "typing filters the entries without case" '["Smoke Alpha one"]' clip_drawn
  clip_from="$(clip_lines "$sandbox/clipboard-terminal.log")"
  type_keys -k Return || fail "sending Return failed"
  expect_poll "Enter closes the history" 0 layer_count vgs:overlay
  expect_poll "a terminal has the keyboard back, then receives V with Ctrl and Shift" '["enter", 5]' clip_keys_of "$sandbox/clipboard-terminal.log" "$clip_from"
  expect "the pasted entry is on the clipboard" "Smoke Alpha one" clip_holds
  expect_poll "the pasted text moves to the front of the history" "Smoke Alpha one" clip_first
  expect "a paste shows no notice" quiet clip_no_card_past 0

  # Shift+Enter puts the entry on the clipboard and sends no key.
  clip_open "copy"
  type_keys "beta" || fail "typing the filter failed"
  expect_poll "the filter finds the second entry" '["smoke beta two"]' clip_drawn
  clip_from="$(clip_lines "$sandbox/clipboard-terminal.log")"
  type_keys -M shift -k Return -m shift || fail "sending Shift+Return failed"
  expect_poll "Shift+Enter closes the history" 0 layer_count vgs:overlay
  expect_poll "Shift+Enter puts the entry on the clipboard" "smoke beta two" clip_holds
  expect_poll "the copied entry is first in the history" "smoke beta two" clip_first
  expect "Shift+Enter gives the terminal the keyboard back and no key" '["enter"]' clip_keys_of "$sandbox/clipboard-terminal.log" "$clip_from"
  close_toplevel "$clip_terminal_pid" "the terminal helper exits 0 on SIGTERM"
fi

# Another application: an image entry, pasted with Ctrl+V alone.
if clip_window "$sandbox/clipboard-app.log" smoke.clipboard-app "Clipboard application"; then
  clip_app_pid="$toplevel_pid"
  clip_open "application"
  type_keys "png" || fail "typing the filter failed"
  expect_poll "the filter finds the image entry" '["PNG image"]' clip_drawn
  clip_from="$(clip_lines "$sandbox/clipboard-app.log")"
  type_keys -k Return || fail "sending Return failed"
  expect_poll "Enter closes the history over an application" 0 layer_count vgs:overlay
  expect_poll "an application has the keyboard back, then receives V with Ctrl alone" '["enter", 4]' clip_keys_of "$sandbox/clipboard-app.log" "$clip_from"
  expect "the pasted image is on the clipboard under its type" same clip_holds_image
  expect_poll "the pasted image moves to the front of the history" "PNG image" clip_first
  close_toplevel "$clip_app_pid" "the application helper exits 0 on SIGTERM"
fi

# A window no desktop entry names: no key, a notice, the entry on the clipboard.
expected_errors+=('clipboard: (pasteEntry|copy) key not sent: refused: input=unknown-application')
expected_errors+=('QML Image at .*/Overlay\.qml\[[0-9:]+\]: Cannot open: file://.*/clipboard/images-moved/')
if clip_window "$sandbox/clipboard-unknown.log" smoke.clipboard-unknown "Clipboard unknown"; then
  clip_unknown_pid="$toplevel_pid"
  clip_open "unknown"
  type_keys "first" || fail "typing the filter failed"
  expect_poll "the filter finds the first copy" '["smoke first copy"]' clip_drawn
  clip_from="$(clip_lines "$sandbox/clipboard-unknown.log")"
  type_keys -k Return || fail "sending Return failed"
  expect_poll "Enter closes the history over an unknown window" 0 layer_count vgs:overlay
  expect_poll "a paste the core refuses shows a notice" 1 clip_cards
  expect_poll "the paste notice confirms the copy and explains the missing target" 1 plugin_card_count Clipboard "Paste failed" "Copied to the clipboard. VGS could not identify the active app. Paste it in your app."
  expect "a change of an entry the history does not hold is refused" "refused: entry=unknown" clip_invoke pin "$clip_no_id"
  expect_poll "the refused change shows a notice" 2 clip_cards
  expect_poll "the missing entry notice offers another choice" 1 plugin_card_count Clipboard "Entry not found" "Choose another entry."
  expect "an unknown window has the keyboard back and receives no key" '["enter"]' clip_keys_of "$sandbox/clipboard-unknown.log" "$clip_from"
  expect "the entry stays on the clipboard" "smoke first copy" clip_holds
  clip_press c || fail "unknown: typing SUPER+C failed"
  expect_poll "a copy shortcut the core refuses shows a notice" 3 clip_cards
  expect_poll "the copy notice offers Copy in the app" 1 plugin_card_count Clipboard "Copy failed" "VGS could not identify the active app. Use Copy in your app."
  expect "an unknown window receives no key for the shortcut" none clip_no_key "$sandbox/clipboard-unknown.log" "$clip_from"
  close_toplevel "$clip_unknown_pid" "the unknown helper exits 0 on SIGTERM"
fi

# Pin, remove and clear, from the keyboard. Each paste above copied its
# entry again, so the last one pasted is first.
expect_poll "the last pasted entry is first in the history" "smoke first copy" clip_first
clip_open "edit"
expect_poll "the history draws its five entries" '["smoke first copy", "PNG image", "smoke beta two", "Smoke Alpha one", "smoke after secret"]' clip_drawn
type_keys "x" || fail "typing a filter failed"
expect_poll "a filter no entry holds draws none" 0 clip_drawn_count
type_keys -k Escape || fail "sending Escape failed"
expect_poll "Escape clears the filter" 5 clip_drawn_count
expect "Escape with a filter leaves the history open" 1 layer_count vgs:overlay
type_keys -k Down -k Down || fail "sending Down failed"
expect_poll "Down moves the selection" '["smoke beta two"]' clip_selected
type_keys -M ctrl -k p -m ctrl || fail "sending Ctrl+P failed"
expect_poll "Ctrl+P pins the selected entry" '["smoke beta two"]' clip_pins
expect_poll "a pinned entry is drawn first" '["smoke beta two", "smoke first copy", "PNG image", "Smoke Alpha one", "smoke after secret"]' clip_drawn
expect_poll "the selection stays on the third row" '["PNG image"]' clip_selected
type_keys -k Delete || fail "sending Delete failed"
expect_poll "Delete removes the selected entry" False clip_has "PNG image"
expect_poll "the removed image entry's file is deleted" 0 clip_image_files
type_keys -M shift -k Delete -m shift || fail "sending Shift+Delete failed"
expect_poll "Shift+Delete asks first" true clip_read overlay confirming
expect "the question clears nothing" 4 clip_count
type_keys -k Return || fail "confirming the clear failed"
expect_poll "the confirmed clear keeps the pinned entry alone" '[["text", "smoke beta two"]]' clip_labels
type_keys -k Escape || fail "sending Escape failed"
expect_poll "Escape closes the history" 0 layer_count vgs:overlay
expect "the pin is let go" ok clip_invoke pin "$(clip_id "smoke beta two")"
expect_poll "no entry is pinned" '[]' clip_pins

clip_control_source=
clip_release_control() {
  [[ -n $clip_control_source ]] || return 0
  release_plugin_control vgs.clipboard "$clip_control_source" || return
  clip_control_source=
}
clip_composite_control() { # MUTATION
  local module="$sandbox/tree-$1/shell/plugins/vgs.clipboard"
  copy_tree "$1" &&
    python3 -B "$repo/scripts/smoke/mutate.py" "$1" "$sandbox" &&
    clip_release_control &&
    ln -sT -- "$module" "$home/.config/vgshell/plugins/vgs.clipboard" || return
  clip_control_source="$module"
}

# The control: one copy of the plugin with ten rules removed.
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs[.]clipboard')
smoke_row_abandon=(clip_release_control)
clip_composite_control clipboard-control-watchless ||
  { fail "the watchless clipboard control could not be prepared"; return 1; }
rescan "a rescan builds the clipboard copy with its rules removed"
expect_poll "control: the copy's service is built" True record_exists vgs.clipboard
expect_poll "control: the copy's store is ready" '"ready"' clip_read service store
clip_key || fail "control: typing SUPER+CTRL+V failed"
clip_never_opens() { local got; for _ in $(seq 1 10); do got="$(layer_count vgs:overlay)" || return 1; [[ $got == 0 ]] || { echo opened; return 0; }; sleep 0.2; done; echo closed; }
expect "control: a shortcut that opens nothing leaves the history closed" closed clip_never_opens
clip_copy "smoke control text"
clip_copy_file image/png "$clip_image"
clip_never_records() { local got; for _ in $(seq 1 10); do got="$(clip_labels)" || return 1; [[ $got == '[["text", "smoke beta two"]]' ]] || { echo "$got"; return 0; }; sleep 0.2; done; echo unrecorded; }
expect "control: a watcher whose lines are dropped records no text and no image" unrecorded clip_never_records
clip_composite_control clipboard-control ||
  { fail "the clipboard control could not be prepared"; return 1; }
rescan "a rescan gives the copy its watcher's lines back"
expect_poll "control: the second copy's store is ready" '"ready"' clip_read service store
expect_poll "control: the second copy's watcher has reported the clipboard it found" read clip_watcher_read
expect_poll "control: the image it found leaves no file" 0 clip_image_files
clip_cards_before="$(clip_cards)" || clip_cards_before=unread
expect "control: the copy refuses a change of an entry the history does not hold" "refused: entry=unknown" clip_invoke pin "$clip_no_id"
expect "control: a refusal without its notice shows none" quiet clip_no_card_past "$clip_cards_before"
clip_copy_file image/png "$clip_image"
expect_poll "control: the copy records the image" True clip_has "PNG image"
clip_copy "smoke control one"
expect_poll "control: the copy records again" True clip_has "smoke control one"
clip_copy_secret "smoke control secret"
expect_poll "control: a helper without the secret checks records the secret" True clip_has "smoke control secret"
clip_copy "smoke control two"
expect_poll "control: the copy records the copy after the secret" True clip_has "smoke control two"
if clip_window "$sandbox/clipboard-control.log" smoke.clipboard-terminal "Clipboard terminal"; then
  clip_control_pid="$toplevel_pid"
  expect "control: the copy's history is summoned" ok clip_invoke toggle
  expect_poll "control: the copy's history maps" 1 layer_count vgs:overlay
  clip_focused "control: the copy's history holds the keyboard"
  type_keys "beta" || fail "control: typing the filter failed"
  expect_poll "control: the typed filter reaches the search field" '"beta"' clip_read overlay filter
  clip_unfiltered() { local got; for _ in $(seq 1 10); do got="$(clip_drawn)" || return 1; [[ $got != '["smoke beta two"]' ]] || { echo filtered; return 0; }; sleep 0.2; done; echo unfiltered; }
  expect "control: a filter the overlay does not send leaves every entry drawn" unfiltered clip_unfiltered
  expect_poll "control: a thumbnail whose URL names another directory is not decoded" "[[\"$clip_store/images-moved/${clip_png##*/}\", \"error\"]]" clip_thumbs
  clip_from="$(clip_lines "$sandbox/clipboard-control.log")"
  type_keys -k Return || fail "control: sending Return failed"
  expect_poll "control: Enter closes the copy's history" 0 layer_count vgs:overlay
  expect_poll "control: a terminal sent the application's chord receives V with Ctrl alone" '["enter", 4]' clip_keys_of "$sandbox/clipboard-control.log" "$clip_from"
  clip_from="$(clip_lines "$sandbox/clipboard-control.log")"
  clip_press c || fail "control: typing SUPER+C failed"
  expect_poll "control: a terminal sent the application's copy chord receives C with Ctrl alone" '[[4, 46]]' clip_chords_of "$sandbox/clipboard-control.log" "$clip_from"
  clip_from="$(clip_lines "$sandbox/clipboard-control.log")"
  clip_press v || fail "control: typing SUPER+V failed"
  expect_poll "control: a terminal sent the application's paste chord receives V with Ctrl alone" '[[4, 47]]' clip_chords_of "$sandbox/clipboard-control.log" "$clip_from"
  expect "control: the text-paste contract rejects Ctrl+V" rejected clip_paste_contract "$sandbox/clipboard-control.log" "$clip_from" '[[5, 47]]'
  close_toplevel "$clip_control_pid" "the control's terminal helper exits 0 on SIGTERM"
fi
if clip_end_watcher "control"; then expect "control: a service that starts no watcher again leaves none" 0 clip_watcher_returns; fi
clip_release_control
rescan "a rescan restores the clipboard plugin"
expect_poll "the restored service is built" True record_exists vgs.clipboard
expect_poll "the restored store is ready" '"ready"' clip_read service store

# The copy, paste and cut shortcuts. A terminal first: each press sends one
# key, read by its code and the modifiers it arrives with, and a cut sends
# none.
clip_closed() { local got; for _ in $(seq 1 10); do got="$(layer_count vgs:overlay)" || return 1; [[ $got == "$1" ]] || { echo "$got"; return 0; }; sleep 0.2; done; echo "$1"; }
if spawn_display "$sandbox/clipboard-keys-terminal.log" "${shell_env[@]}" CLIPBOARD_IMAGE="$clip_image" -- "$sandbox/clipboard-cli" smoke.clipboard-terminal "Clipboard terminal"; then
  clip_keys_pid="$spawn_pid"
  acquire_toplevel "$clip_keys_pid" "$sandbox/clipboard-keys-terminal.log"
  expect_poll "the CLI-route terminal has the keyboard" '["smoke.clipboard-terminal", "Clipboard terminal"]' active_window
  clip_copy "smoke shortcut text"
  expect_poll "the shortcut text is on the clipboard" "smoke shortcut text" clip_holds
  clip_from="$(clip_lines "$sandbox/clipboard-keys-terminal.log")"
  clip_press c || fail "terminal: typing SUPER+C failed"
  expect_poll "SUPER+C sends a terminal C with Ctrl and Shift" '[[5, 46]]' clip_chords_of "$sandbox/clipboard-keys-terminal.log" "$clip_from"
  clip_from="$(clip_lines "$sandbox/clipboard-keys-terminal.log")"
  clip_press v || fail "terminal: typing SUPER+V failed"
  expect_poll "SUPER+V sends a terminal V with Ctrl and Shift" '[[5, 47]]' clip_chords_of "$sandbox/clipboard-keys-terminal.log" "$clip_from"
  expect "the text-paste contract keeps Ctrl+Shift+V" pass clip_paste_contract "$sandbox/clipboard-keys-terminal.log" "$clip_from" '[[5, 47]]'
  expect "SUPER+V over a terminal opens no clipboard history" 0 clip_closed 0
  clip_from="$(clip_lines "$sandbox/clipboard-keys-terminal.log")"
  clip_press x || fail "terminal: typing SUPER+X failed"
  expect "SUPER+X sends a terminal no key" none clip_no_key "$sandbox/clipboard-keys-terminal.log" "$clip_from"
  clip_copy_file image/png "$clip_image"
  expect_poll "the image is on the clipboard" same clip_holds_image

  # Restore today's image key in the disposable plugin. The same contract
  # must reject it, and the common native image reader must receive none.
  publish_plugin_control clipboard-image-text-chord vgs.clipboard clip_control_source ||
    { fail "could not publish the clipboard-image-text-chord control"; return 1; }
  rescan "control: the prior image-paste rule is loaded"
  expect_poll "control: the prior-rule service is ready" '"ready"' clip_read service store
  clip_from="$(clip_lines "$sandbox/clipboard-keys-terminal.log")"
  clip_press v || fail "control: typing SUPER+V over an image failed"
  expect_poll "control: today's rule sends the terminal Ctrl+Shift+V" '[[5, 47]]' clip_chords_of "$sandbox/clipboard-keys-terminal.log" "$clip_from"
  expect "control: the image-paste contract rejects today's rule" rejected clip_paste_contract "$sandbox/clipboard-keys-terminal.log" "$clip_from" '[[4, 47]]'
  expect "control: today's rule does not reach the native Ctrl+V image reader" absent clip_cli_image "$sandbox/clipboard-keys-terminal.log" "$clip_from"
  clip_release_control
  rescan "the clipboard-kind image rule is restored"
  expect_poll "the image-rule service is ready" '"ready"' clip_read service store
  clip_from="$(clip_lines "$sandbox/clipboard-keys-terminal.log")"
  clip_press v || fail "terminal: typing SUPER+V over an image failed"
  expect_poll "SUPER+V sends a terminal image to the CLI with Ctrl alone" '[[4, 47]]' clip_chords_of "$sandbox/clipboard-keys-terminal.log" "$clip_from"
  expect "the image-paste contract accepts Ctrl+V" pass clip_paste_contract "$sandbox/clipboard-keys-terminal.log" "$clip_from" '[[4, 47]]'
  expect_poll "the shared Claude, Pi, Copilot and Codex route reads the same clipboard image" same clip_cli_image "$sandbox/clipboard-keys-terminal.log" "$clip_from"
  close_toplevel "$clip_keys_pid" "the shortcuts' terminal helper exits 0 on SIGTERM"
fi
smoke_row_abandon=()

# A class named only by NoDisplay, then a terminal whose class no entry
# names. Each assertion reads the actual key and modifiers from the client.
if clip_window "$sandbox/clipboard-hidden.log" smoke.clipboard-hidden "Clipboard dialog"; then
  clip_hidden_pid="$toplevel_pid"
  for clip_hidden_key in c v x; do
    clip_from="$(clip_lines "$sandbox/clipboard-hidden.log")"
    clip_press "$clip_hidden_key" || fail "NoDisplay: typing SUPER+$clip_hidden_key failed"
    case $clip_hidden_key in c) clip_hidden_code=46;; v) clip_hidden_code=47;; x) clip_hidden_code=45;; esac
    expect_poll "SUPER+$clip_hidden_key reaches the NoDisplay application with Ctrl alone" "[[4, $clip_hidden_code]]" clip_chords_of "$sandbox/clipboard-hidden.log" "$clip_from"
  done
  close_toplevel "$clip_hidden_pid" "the NoDisplay helper exits 0 on SIGTERM"
fi
if spawn_display "$sandbox/clipboard-custom.log" "${shell_env[@]}" -- "$sandbox/clipboard-custom-terminal" smoke.clipboard-custom "Custom terminal"; then
  clip_custom_pid="$spawn_pid"
  acquire_toplevel "$clip_custom_pid" "$sandbox/clipboard-custom.log"
  expect_poll "the custom-class terminal has the keyboard" '["smoke.clipboard-custom", "Custom terminal"]' active_window
  clip_copy "smoke custom terminal text"
  expect_poll "the custom-terminal text is on the clipboard" "smoke custom terminal text" clip_holds
  for clip_custom_key in c v; do
    clip_from="$(clip_lines "$sandbox/clipboard-custom.log")"
    clip_press "$clip_custom_key" || fail "custom terminal: typing SUPER+$clip_custom_key failed"
    case $clip_custom_key in c) clip_custom_code=46;; v) clip_custom_code=47;; esac
    expect_poll "SUPER+$clip_custom_key reaches the executable-matched terminal with Ctrl and Shift" "[[5, $clip_custom_code]]" clip_chords_of "$sandbox/clipboard-custom.log" "$clip_from"
  done
  clip_from="$(clip_lines "$sandbox/clipboard-custom.log")"
  clip_press x || fail "custom terminal: typing SUPER+X failed"
  expect "SUPER+X sends the custom-class terminal no key" none clip_no_key "$sandbox/clipboard-custom.log" "$clip_from"
  close_toplevel "$clip_custom_pid" "the custom-class terminal helper exits 0 on SIGTERM"
else
  fail "the custom-class terminal maps"
fi

# An application, then the launcher's search field over it: a layer, which
# has the keyboard while Hyprland's active window is still the application.
clip_launcher_before="$(plugin_enabled vgs.launcher)" || clip_launcher_before=unread
clip_field() { ipc smoke readShownDescendant overlay vgs.launcher QQuickTextInput "$1"; }
clip_field_stays() { local got; for _ in $(seq 1 10); do got="$(clip_field text)" || return 1; [[ $got == "$1" ]] || { echo "$got"; return 0; }; sleep 0.2; done; echo "$1"; }
if clip_window "$sandbox/clipboard-keys-app.log" smoke.clipboard-app "Clipboard application"; then
  clip_keys_pid="$toplevel_pid"
  clip_copy "smoke shortcut paste"
  expect_poll "the paste text is on the clipboard" "smoke shortcut paste" clip_holds
  for clip_key_name in c v x; do
    clip_from="$(clip_lines "$sandbox/clipboard-keys-app.log")"
    clip_press "$clip_key_name" || fail "application: typing SUPER+$clip_key_name failed"
    expect_poll "SUPER+$clip_key_name sends an application a key with Ctrl" '[4]' clip_keys_of "$sandbox/clipboard-keys-app.log" "$clip_from"
  done
  expect "SUPER+V over an application opens no clipboard history" 0 clip_closed 0

  expect "enabling the launcher is allowed" ok ipc shell setPluginEnabled vgs.launcher true
  expect_poll "the launcher service is built" True record_exists vgs.launcher

  # The control of the capture submap: the layer without the plugin's copy,
  # paste and cut binds inside its two capture submaps, loaded by Hyprland.
  clip_layer="$home/.local/state/vgshell/hypr/vgs.lua"
  clip_capture_bind='    hl\.bind\(.*hl\.dsp\.global\("vgs\.clipboard:(copy|paste|cut)"\)'
  clip_capture_binds() { python3 -c 'import re,sys; print(sum(1 for line in open(sys.argv[1]) if re.match(sys.argv[2], line)))' "$clip_layer" "$clip_capture_bind"; }
  expect "the layer repeats the copy, paste and cut binds in both capture submaps" 6 clip_capture_binds
  cp -p -- "$clip_layer" "$sandbox/clipboard-layer.kept"
  python3 -c 'import re,sys
from pathlib import Path
path = Path(sys.argv[1])
assert not path.is_symlink()
lines = path.read_text().splitlines(keepends=True)
kept = [line for line in lines if not re.match(sys.argv[2], line)]
assert len(lines) - len(kept) == 6, len(lines) - len(kept)
path.write_text("".join(kept))' "$clip_layer" "$clip_capture_bind" || fail "control: the layer's capture binds are taken out"
  expect "control: Hyprland loads the layer without the capture binds" ok hypr reload config-only
  expect "control: the launcher opens over the application" ok ipc vgs.launcher invoke toggle ''
  expect_poll "control: the launcher holds the keyboard" true ipc smoke activeFocusIn overlay vgs.launcher
  expect_poll "control: the open launcher puts Hyprland in the capture submap" vgs:capture key_submap
  clip_press v || fail "control: typing SUPER+V in the capture submap failed"
  expect_poll "control: without the binds in the capture submap the launcher's field takes the key as text, not the paste" '"v"' clip_field text
  expect "control: the loaded layer still holds no capture bind of the plugin" 0 clip_capture_binds
  expect "control: the launcher closes" ok ipc vgs.launcher invoke toggle ''
  expect_poll "control: the closed launcher leaves no overlay" 0 layer_count vgs:overlay
  cp -p -- "$sandbox/clipboard-layer.kept" "$clip_layer"
  expect "Hyprland loads the layer the shell wrote again" ok hypr reload config-only
  expect "the layer holds its capture binds again" 6 clip_capture_binds

  expect "the launcher opens over the application" ok ipc vgs.launcher invoke toggle ''
  expect_poll "the launcher is the one overlay" 1 layer_count vgs:overlay
  expect_poll "the open launcher puts Hyprland in the capture submap" vgs:capture key_submap
  expect_poll "the launcher holds the keyboard" true ipc smoke activeFocusIn overlay vgs.launcher
  expect "the application is still Hyprland's active window" '["smoke.clipboard-app", "Clipboard application"]' active_window
  expect_poll "the launcher's search field starts empty" '""' clip_field text

  # The control: the same key sent to the active window alone.
  clip_from="$(clip_lines "$sandbox/clipboard-keys-app.log")"
  expect "control: a paste key is sent to the active window" ok hypr dispatch 'hl.dsp.send_shortcut({ mods = "CTRL", key = "v", window = "class:smoke.clipboard-app" })'
  expect_poll "control: the application under the launcher receives the key with Ctrl" '[4]' clip_presses_of "$sandbox/clipboard-keys-app.log" "$clip_from"
  expect "control: a key sent to the active window leaves the launcher's field empty" '""' clip_field_stays '""'
  expect_poll "control: the launcher holds the keyboard again" true ipc smoke activeFocusIn overlay vgs.launcher

  clip_from="$(clip_lines "$sandbox/clipboard-keys-app.log")"
  clip_press v || fail "launcher: typing SUPER+V failed"
  expect_poll "SUPER+V pastes into the launcher's search field" '"smoke shortcut paste"' clip_field text
  expect "the paste leaves Hyprland in the capture submap" vgs:capture key_submap
  expect "SUPER+V over the launcher opens no clipboard history" 1 clip_closed 1
  expect "the launcher still holds the keyboard" true ipc smoke activeFocusIn overlay vgs.launcher
  type_keys -M ctrl -k a -m ctrl || fail "launcher: selecting the field's text failed"
  expect_poll "the field's text is selected" '"smoke shortcut paste"' clip_field selectedText
  clip_copy "smoke shortcut other"
  expect_poll "another text is on the clipboard" "smoke shortcut other" clip_holds
  clip_press c || fail "launcher: typing SUPER+C failed"
  expect_poll "SUPER+C copies the launcher field's selection" "smoke shortcut paste" clip_holds
  expect "the copy leaves Hyprland in the capture submap" vgs:capture key_submap
  expect "a copy leaves the field's text" '"smoke shortcut paste"' clip_field text
  clip_copy "smoke shortcut other"
  expect_poll "the other text is on the clipboard again" "smoke shortcut other" clip_holds
  clip_press x || fail "launcher: typing SUPER+X failed"
  expect_poll "SUPER+X cuts the launcher field's selection" '""' clip_field text
  expect_poll "the cut text is on the clipboard" "smoke shortcut paste" clip_holds
  expect "the application under the launcher received no key from the shortcuts" none clip_no_key "$sandbox/clipboard-keys-app.log" "$clip_from"
  expect "the launcher closes" ok ipc vgs.launcher invoke toggle ''
  expect_poll "the closed launcher leaves no overlay" 0 layer_count vgs:overlay
  if [[ $clip_launcher_before != True ]]; then expect "the launcher is disabled again" ok ipc shell setPluginEnabled vgs.launcher false; fi
  close_toplevel "$clip_keys_pid" "the shortcuts' application helper exits 0 on SIGTERM"
fi

expect "disabling the clipboard history is allowed" ok ipc shell setPluginEnabled vgs.clipboard false
expect_poll "disabling listed the id" '[true, false]' clip_listed
expect_poll "the disabled history leaves no service" False record_exists vgs.clipboard
expect_poll "the disabled history holds no registration" '[[], []]' clip_lent
expect_poll "the disabled history leaves no watcher" 0 clip_watchers
notes_off "clipboard"
rm -f -- "$home/.local/share/applications/smoke.clipboard-terminal.desktop" "$home/.local/share/applications/smoke.clipboard-app.desktop" \
  "$home/.local/share/applications/smoke.clipboard-hidden.desktop" "$home/.local/share/applications/smoke.clipboard-executable.desktop"
hypr_lua_restore clipboard || fail "the clipboard row puts the harness hyprland.lua back"
expect "the nested instance reloads the harness hyprland.lua" ok hypr reload config-only
