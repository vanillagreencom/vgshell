# Sourced by harness.sh. The readings every application window passes, the
# summon host's `window` kind (D044): rows/windows.sh runs them on
# Settings and rows/devtools.sh on Dev Tools. Every reading comes from the nested instance: `clients -j`,
# `activewindow -j`, a pixel of its output and the toplevel helper's
# keyboard log.

# window_fit ID TITLE: `fitted` while the window TITLE of plugin ID is as
# tall as its page, else the readings. window_fit_judge FIT NATIVE SIZES
# judges them: FIT the probe's windowFitState, NATIVE the plugin's own box,
# which the size Qt took fills, and SIZES the clients' sizes in Hyprland.
# Qt must hold the height Hyprland reports. A window the host has not
# resized since it mapped, phase `initial`, as one that keeps its own
# height, is exactly the page's height. One the host placed must have
# handled the page's present height and confirmed the size it read back, and
# is that height or one pixel more, never less, so it cuts no line of the
# page. Hyprland 0.57.2 resizes round the centre and rounds that box half
# away from zero (DefaultFloatingAlgorithm.cpp resizeTarget, hyprutils
# CBox::round): an odd growth whose centred top passes above the output
# layout's origin ends one pixel taller, and every other one is exact.
window_fit() { # ID TITLE
  local fit native sizes
  fit="$(ipc smoke windowFitState window "$1")" || return
  native="$(ipc smoke instanceGeometry window "$1")" || return
  sizes="$(window_of "$2" size)" || return
  [[ $fit == \{* && $native == \[* && $sizes == \[* ]] || { printf 'fit=%s native=%s sizes=%s\n' "$fit" "$native" "$sizes"; return; }
  window_fit_judge "$fit" "$native" "$sizes"
}
window_fit_judge() { # FIT NATIVE SIZES
  python3 -c 'import json,sys
fit, native, sizes = (json.loads(v) for v in sys.argv[1:])
height = sizes[0][1] if len(sizes) == 1 else None
extra = None if height is None or native[3] != height else height - fit["contentHeight"]
placed = fit["phase"] == "ready" and fit["confirmed"] and fit["handledContent"] == fit["contentHeight"]
fitted = extra == 0 if fit["phase"] == "initial" else placed and extra in (0, 1)
print("fitted" if fitted else json.dumps({"fit": fit, "native": native, "sizes": sizes}))' "$@"
}

# open_toplevel LOG APP_ID TITLE [MODE]: the toplevel helper mapped as a window
# of class APP_ID, its pid left in toplevel_pid; 1, with its log on
# stderr, when it does not map within 5 s. Its log holds `mapped`, then
# each keyboard event it receives. close_toplevel PID LABEL [cleanup]: that helper
# stopped through its retained recorder pidfd, LABEL passing when it exits 0
# on SIGTERM. cleanup releases the same owner but reports any exit status:
# smoke_row kills row-owned children before its abandonment callback.
# A failed mapping closes the acquired helper before returning.
toplevel_pid=""
declare -A toplevel_owners=()
acquire_toplevel() { # PID LOG: also used by custom native fixture launches
  local pid="$1" owner=$BASHPID token
  token="$(display_record_call native-acquire "$pid" "$owner" "$2")" || return 1
  # An older caller must keep its token even if Bash reuses its child's PID.
  if [[ ${toplevel_owners[$pid]+held} ]]; then
    display_record_call native-close "$token" "$stop_lock_wait_s" >/dev/null || return 1
    wait "$pid" || true
    fail "toplevel: acquisition=pid-collision pid=$pid"
    return 1
  fi
  toplevel_owners[$pid]="$token"
}
open_toplevel() { # LOG APP_ID TITLE [MODE]
  toplevel_pid=""
  spawn_display "$1" "${shell_env[@]}" -- "$sandbox/toplevel" "${@:4}" "$2" "$3" || return 1
  toplevel_pid="$spawn_pid"
  if ! acquire_toplevel "$toplevel_pid" "$1"; then toplevel_pid=""; return 1; fi
  for _ in $(seq 1 25); do
    grep -qxF -- "mapped $2" "$1" && return 0
    kill -0 -- "$toplevel_pid" 2>/dev/null || break
    sleep 0.2
  done
  cat -- "$1" >&2
  close_toplevel "$toplevel_pid" "the unmapped toplevel helper exits" || return 1
  toplevel_pid=""
  return 1
}
close_toplevel() { # PID LABEL [cleanup]
  local status=0 token
  if [[ -z $1 ]]; then fail "$2: owner=unacquired"; return 1; fi
  token="${toplevel_owners[$1]-}"
  if [[ -z $token ]]; then fail "$2: owner=unacquired"; return 1; fi
  if ! display_record_call native-close "$token" "$stop_lock_wait_s" >/dev/null; then
    fail "$2: owner=close-failed"
    return 1
  fi
  unset 'toplevel_owners[$1]'
  wait "$1" || status=$?
  [[ $toplevel_pid != "$1" ]] || toplevel_pid=""
  [[ $other_pid != "$1" ]] || other_pid=""
  if [[ ${3:-} == cleanup ]]; then
    ok "$2: exit=$status"
  elif [[ $status -eq 0 ]]; then
    ok "$2"
  else
    fail "$2: exit=$status"
  fi
}

# The toplevel helper beside a window, of a class no rule floats, so it
# tiles under the floating window.
other_pid=""
other_log=""
open_other() { # LOG [MODE]
  other_pid=""
  other_log="$1"
  open_toplevel "$other_log" smoke.other "Other window" "${@:2}" || return 1
  other_pid="$toplevel_pid"
}
close_other() { close_toplevel "$other_pid" "$1"; } # LABEL
# toplevel_address PID: the address of the one window PID maps, or
# clients=<n>.
toplevel_address() { hypr -j clients | python3 -c 'import json,sys; cs=[c["address"] for c in json.load(sys.stdin) if c["pid"] == int(sys.argv[1])]; print(cs[0] if len(cs) == 1 else "clients=%d" % len(cs))' "$1"; }
other_address() { toplevel_address "$other_pid"; }
# How many lines of the helper's log match PATTERN, a grep -E pattern.
other_events() { local status=0; grep -cE -- "$1" "$other_log" || status=$?; [[ $status -le 1 ]]; }

# window_keyboard ID: true while Qt holds plugin ID's `window` activated,
# its root item holding the active focus, false once the shell has read
# the keyboard leaving it. Qt's Wayland client can drop a keyboard that
# returns in one batch with the reply to the leave's sync, so a row waits for false
# before a dispatch returns the keyboard, and for true before it types.
window_keyboard() { ipc smoke windowFocused window "$1"; }

# The address of the one shell window titled TITLE, or windows=<n>.
window_address() { window_of "$1" address | python3 -c 'import json,sys; t=sys.stdin.read().strip(); print(json.loads(t)[0] if t.startswith("[") else t)'; }
# `placed` when the one shell window titled TITLE sits where the `vgs:window`
# rule and the window host put it: its centre across within 1 px of its
# monitor's, its top within 1 px of `size.window.topShare` of the
# monitor's height, rounded half up as the rule's `rint` rounds it, and its
# bottom at or above the cap's (OverlayState.windowRoom): that top plus
# `size.window.tallHeightShare` of the monitor's height, or the monitor's
# bottom less the reserved bottom edge and `size.window.gutter` when that
# is higher; else the readings that miss. SHARE and CAP stand in for the
# top's and the cap's tokens, for the controls.
window_placed() { # TITLE [SHARE [CAP]]
  local clients monitors share cap gutter
  clients="$(hypr -j clients)" && monitors="$(hypr -j monitors)" || return 1
  share="${2:-$(ipc smoke themeValue size.window.topShare)}" && cap="${3:-$(ipc smoke themeValue size.window.tallHeightShare)}" && gutter="$(ipc smoke themeValue size.window.gutter)" || return 1
  python3 -c '
import json, math, sys
clients, monitors, share, cap, gutter = (json.loads(a) for a in sys.argv[1:6])
cs = [c for c in clients if c["class"] == sys.argv[6] and c["title"] == sys.argv[7] and c["mapped"]]
if len(cs) != 1: print("windows=%d" % len(cs)); sys.exit()
c = cs[0]
m = next(m for m in monitors if m["id"] == c["monitor"])
mw, mh = m["width"] / m["scale"], m["height"] / m["scale"]
x, y, w, h = c["at"] + c["size"]
top = m["y"] + math.floor(share * mh + 0.5)
bottom = min(m["y"] + mh - m["reserved"][3] - gutter, top + math.floor(cap * mh))
out = []
if abs(x + w / 2 - (m["x"] + mw / 2)) > 1: out.append("centre-x=%g want=%g" % (x + w / 2, m["x"] + mw / 2))
if abs(y - top) > 1: out.append("top=%g want=%g" % (y, top))
if y + h > bottom + 1: out.append("bottom=%g cap-bottom=%g" % (y + h, bottom))
print(" ".join(out) or "placed")' "$clients" "$monitors" "$share" "$cap" "$gutter" "$shell_class" "$1"
}
# window_misplaced TITLE SHARE [CAP]: `not-placed` when window_placed reads
# the window anywhere but placed at SHARE and CAP, else `placed`.
window_misplaced() { local r; r="$(window_placed "$@")" || return; [[ $r == placed ]] && echo placed || echo not-placed; }

# The border the readings look for: a size and two colours no theme draws,
# with no rounding, so the middle of a window's left edge shows the border
# alone. The Hyprland layer applies the theme's border and radius in a
# `config.reloaded` callback, and Hyprland v0.56.2 runs an event's callbacks
# in the order they registered (`CLuaEventHandler::dispatch`), so this
# border is set in a callback of its own after the layer's line and holds
# over the theme's. Hyprland draws the border
# outside the window's box. window_border_on appends it to the nested
# instance's hyprland.lua and reloads; window_border_off puts the file back
# as window_border_on found it and reloads.
window_border_lua='hl.on("config.reloaded", function() hl.config({ general = { border_size = 4, col = { active_border = "rgba(ff0000ff)", inactive_border = "rgba(0000ffff)" } }, decoration = { rounding = 0 } }) end)'
window_border_on() {
  cp -- "$home/.config/hypr/hyprland.lua" "$sandbox/hyprland-before-border.lua"
  printf '%s\n' "$window_border_lua" >>"$home/.config/hypr/hyprland.lua"
  expect "the nested instance reloads with the window rows' border" ok hypr reload config-only
  expect "the window rows' border size is set" 4 window_border_size
}
window_border_off() {
  if cp -- "$sandbox/hyprland-before-border.lua" "$home/.config/hypr/hyprland.lua.next" && mv -T -- "$home/.config/hypr/hyprland.lua.next" "$home/.config/hypr/hyprland.lua"; then
    ok "hyprland.lua is put back after the window rows' border"
  else
    fail "hyprland.lua is put back after the window rows' border"
  fi
  expect "the nested instance reloads without the window rows' border" ok hypr reload config-only
}
window_border_size() { hypr -j getoption general:border_size | python3 -c 'import json,sys; print(json.load(sys.stdin)["int"])'; }
# edge_pixels TITLE [LEFT_OFFSETS...]: the colour at each layout-pixel
# offset left of the one shell window titled TITLE, at the height of its
# middle. With no offsets, it samples the whole border the row set.
edge_pixels() {
  local box x y colours=() offset colour border offset_args=()
  box="$(one_window "$1")" && [[ $box == \[* ]] || { echo "$box"; return; }
  shift
  if (( $# == 0 )); then
    border="$(window_border_size)" || return
    for offset in $(seq 1 "$border"); do offset_args+=("$offset"); done
    set -- "${offset_args[@]}"
  fi
  read -r x y < <(python3 -c 'import json,sys; b=json.loads(sys.argv[1]); print(b[0], b[1] + b[3] // 2)' "$box")
  for offset; do colour="$(pixel "$((x - offset))" "$y")" || { echo "$colour"; return; }; colours+=("$colour"); done
  echo "${colours[*]}"
}
# no_border_colour COLOUR: `none` when COLOUR is neither border colour,
# else COLOUR.
no_border_colour() { [[ $1 == ff0000 || $1 == 0000ff ]] && echo "$1" || echo none; }
# past_border TITLE: what the pixel one past the border's size shows, read
# as no_border_colour reads it.
past_border() { local c border; border="$(window_border_size)" || return; c="$(edge_pixels "$1" "$((border + 1))")" || return; no_border_colour "$c"; }
window_border_expect() { # COLOUR
  local border out=() i
  border="$(window_border_size)" || return
  for i in $(seq 1 "$border"); do out+=("$1"); done
  echo "${out[*]}"
}
window_move_dx=40
window_move_dy=30
window_move_delta() { printf '[%s, %s]\n' "$window_move_dx" "$window_move_dy"; }

# app_window_rows TITLE ID: the one shell window titled TITLE, plugin ID's
# `window`, open and just mapped, is a Hyprland window: one client of the
# shell's class, floating and placed by the `vgs:window` rule, centred across
# at the pinned top, and ending inside its cap, and focused;
# its border is 4 px of the active colour while it is focused and of the
# inactive colour while the toplevel helper is; a move dispatch moves it
# and a focus dispatch focuses it; an Escape typed while the helper has the
# keyboard reaches the helper and leaves the window open, and one typed
# while the window has it closes the window through the host. The shell
# reads the window losing the keyboard before the dispatch returns it and
# holding it again before the Escape. It leaves no window open, no helper
# running and hyprland.lua as it found it.
app_window_rows() {
  local title="$1" id="$2" address at_before keys_before
  expect_poll "$title is one client of the shell's class titled $title" 1 window_count "$title"
  expect_poll "the $title window floats" '[true]' window_of "$title" floating
  geometry expect_poll "the $title window is centred across its monitor at the pinned top and ends inside its cap" placed window_placed "$title"
  geometry expect "control: the $title window read against a top share of 0.35 is not placed" not-placed window_misplaced "$title" 0.35
  geometry expect "control: the $title window read against a height share of 0.05 is not placed" not-placed window_misplaced "$title" "" 0.05
  expect_poll "the $title window is focused" "[\"$shell_class\", \"$title\"]" active_window
  expect_poll "the shell reads the $title window holding the keyboard" true window_keyboard "$id"
  window_border_on
  render expect_poll "the focused $title window's border is the active colour across its set layout-pixel size" "$(window_border_expect ff0000)" edge_pixels "$title"
  render expect "the $title window's border ends at its size" none past_border "$title"
  if open_other "$sandbox/toplevel-$id.log"; then
    expect_poll "the helper beside $title takes the focus" '["smoke.other", "Other window"]' active_window
    expect_poll "the shell reads the $title window without the keyboard" false window_keyboard "$id"
    render expect_poll "the unfocused $title window's border is the inactive colour across its set layout-pixel size" "$(window_border_expect 0000ff)" edge_pixels "$title"
    if address="$(window_address "$title")" && [[ $address == 0x* ]]; then
      at_before="$(window_of "$title" at)"
      # moved: how far the window's top-left moved since at_before, as
      # [dx, dy], or what window_of answered.
      moved() {
        local now
        now="$(window_of "$title" at)" && [[ $now == \[* ]] || { echo "$now"; return; }
        python3 -c 'import json,sys; a=json.loads(sys.argv[1])[0]; b=json.loads(sys.argv[2])[0]; print(json.dumps([b[0] - a[0], b[1] - a[1]]))' "$at_before" "$now"
      }
      expect "a layout-pixel move dispatch aimed at the $title window answers ok" ok hypr dispatch "hl.dsp.window.move({ x = $window_move_dx, y = $window_move_dy, relative = true, window = \"address:$address\" })"
      geometry expect_poll "the move dispatch moved the $title window by the requested layout-pixel delta" "$(window_move_delta)" moved
      keys_before="$(other_events '^key ')"
      type_keys -k Escape || fail "typing Escape into the helper beside $title failed"
      expect_poll "an Escape typed while the helper is focused reaches the helper" "$((keys_before + 2))" other_events '^key '
      expect "that Escape leaves the $title window open" 1 window_count "$title"
      expect "a focus dispatch aimed at the $title window answers ok" ok hypr dispatch "hl.dsp.focus({ window = \"address:$address\" })"
      expect_poll "the focus dispatch focused the $title window" "[\"$shell_class\", \"$title\"]" active_window
      expect_poll "the shell reads the $title window holding the keyboard again" true window_keyboard "$id"
      render expect_poll "the refocused $title window's border is the active colour again" "$(window_border_expect ff0000)" edge_pixels "$title"
      type_keys -k Escape || fail "typing Escape into the $title window failed"
      expect_poll "an Escape typed while the $title window is focused closes it" 0 window_count "$title"
      expect_poll "the host dropped the $title window's instance" absent ipc smoke instanceGeometry window "$id"
      expect "that Escape never reached the helper" "$((keys_before + 2))" other_events '^key '
    else
      fail "the $title window's address is unreadable: ${address:-}"
    fi
    close_other "the helper beside $title exits 0 on SIGTERM"
  else
    fail "the toplevel helper maps beside the $title window"
  fi
  # A failed reading above can leave the window open; the rows after these
  # start with none.
  [[ $(window_count "$title") == 0 ]] || ipc shell hide window "$id" >/dev/null || true
  window_border_off
}
