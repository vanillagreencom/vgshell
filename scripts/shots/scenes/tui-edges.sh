# Sourced by scripts/sandbox-shots.sh.

scene_tui-edges_ships() { ships_plugin vgs.sysmon; }

# tui-edges: System Monitor's See all opens the host's btop in the host's
# Ghostty through the real xdg-terminal-exec, first with btop's theme
# target alone shipped and then with Ghostty's beside it, each after one
# `theme apply vgs`. Ghostty pads its grid and keeps the remainder of a
# cell (shell/Core/HyprlandLayer.js, TUI_PADDING) in its own background, so
# the band between the window's edge and btop matches btop only when the
# terminal carries the applied theme. The first window measures that band
# on each side as the lines of the corner's colour, which must differ from
# btop's background there; the second must hold only btop's background in
# the same lines. The launcher runs nothing but System Monitor's btop
# script, byte for byte the sandbox's copy, which execs btop. A last window
# under the catalog's flexoki-light is the light panel. btop draws memory as
# meters (mem_graphs), whose cells up to half the meter hold the gradient's
# start, so the second window's Free meter and the light window's Used
# meter are read as exact colours, as are the light window's process box
# figures, each in a colour of btop's process gradient, and its CPU box
# figures, each in a colour of its CPU or temperature gradient.
tui_edges_windows() { hypr -j clients | py_reply 'import json,sys; print(len([c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui.wide" and c["mapped"]]))'; }

tui_edges_box() { hypr -j clients | py_reply 'import json,sys; c=[c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui.wide" and c["mapped"]]; print("%s %d %d %d %d" % (c[0]["address"], c[0]["at"][0], c[0]["at"][1], c[0]["size"][0], c[0]["size"][1]) if len(c) == 1 else "none")'; }

# tui_edges_running COMM: `running` while a process in the fence's PID
# namespace, whose /proc lists no other, is COMM.
tui_edges_running() {
  python3 -c 'import os,sys
names = set()
for p in os.listdir("/proc"):
    if p.isdigit():
        try: names.add(open("/proc/%s/comm" % p).read().strip())
        except OSError: pass
print("running" if sys.argv[1] in names else "absent")' "$1"
}

# tui_edges_file PATH [LINE]: `present` when PATH exists and, given LINE,
# holds it as a whole line; else `absent`.
tui_edges_file() { if [[ -f $1 ]] && { [[ $# -lt 2 ]] || grep -qxF -- "$2" "$1"; }; then echo present; else echo absent; fi; }

# tui_edges_read KIND [ARG...]: one capture of the TUI window at scale 1.
# `drawn BG` once a quarter of the window's middle is BG, which only btop
# paints (theme_background); `band` the depth in pixels of each side's
# lines that hold nothing but the window corner's colour, then that
# colour, as `L R T B RRGGBB`; `sides BG L R T B` the sides whose outer L,
# R, T or B lines hold a pixel other than BG, or `none`; `meter RRGGBB`
# `held` once 16 pixels of the window's lower left, left of two fifths and
# below half, where btop draws memory, disks and network and neither its
# CPU nor its process box, are RRGGBB; `names BG FAINT START MID END` the
# colour of btop's process gradient, drawn on 4 or more pixels of the
# window's lower right quarter, inside its process box, whose contrast on BG
# is lowest, as `lowest=RRGGBB ratio=R.RR`, or `none`. The gradient is
# btop's own: program names, MemB and Cpu% figures take START, MID and END
# by their own share, faded toward FAINT (inactive_fg) in the rows below
# the first. `cpu BG CSTART CMID CEND TSTART TMID TEND` the same reading
# of btop's CPU (cpu_*) and temperature (temp_*) gradients in the window's
# right half above three tenths of its height, inside its CPU box, where
# btop draws the per-core percentages and temperatures.
tui_edges_read() { # drawn BG | band | sides BG L R T B | meter RRGGBB | names BG FAINT START MID END | cpu BG CSTART CMID CEND TSTART TMID TEND
  local box address x y w h
  box="$(tui_edges_box)" || return
  [[ $box != none ]] || { echo no-window; return; }
  read -r address x y w h <<<"$box"
  # A PPM is binary, which py_reply's text capture would cut at a NUL byte.
  shot_grim "$SHOT_SOCKET" "$SHOT_RUNTIME_DIR" -s 1 -g "$x,$y ${w}x$h" -t ppm - 2>/dev/null | python3 -c '
import sys
data = sys.stdin.buffer.read()
head = data.split(b"\n", 3)
if len(head) != 4 or head[0] != b"P6":
    print("unreadable"); sys.exit(1)
w, h = map(int, head[1].split())
px = head[3]
if len(px) < w * h * 3:
    print("partial"); sys.exit(1)
at = lambda x, y: px[3 * (y * w + x):3 * (y * w + x) + 3]
row = lambda y: {at(x, y) for x in range(w)}
col = lambda x: {at(x, y) for y in range(h)}
kind = sys.argv[1]
if kind == "drawn":
    want = bytes.fromhex(sys.argv[2])
    middle = [at(x, y) for y in range(h // 5, h * 4 // 5) for x in range(w // 5, w * 4 // 5)]
    same = sum(1 for p in middle if p == want)
    print("drawn" if middle and same * 4 >= len(middle) else "share=%.3f" % (same / len(middle) if middle else 0))
elif kind == "band":
    corner = at(0, 0)
    def depth(lines):
        n = 0
        for line in lines:
            if line != {corner}: break
            n += 1
        return n
    print(depth(col(x) for x in range(w)), depth(col(x) for x in range(w - 1, -1, -1)),
          depth(row(y) for y in range(h)), depth(row(y) for y in range(h - 1, -1, -1)), corner.hex())
elif kind == "meter":
    want = bytes.fromhex(sys.argv[2])
    same = sum(1 for y in range(h // 2, h) for x in range(w * 2 // 5) if at(x, y) == want)
    print("held" if same >= 16 else "pixels=%d" % same)
elif kind in ("names", "cpu"):
    bg, *stops = (bytes.fromhex(c) for c in sys.argv[2:])
    # btop_theme.cpp generateGradients, its integer division truncating.
    def gradient(a, m, b):
        stops, span = ([a, m, b], 50) if m else ([a, b], 100)
        out = []
        for i in range(101):
            s = 0 if i <= span else 1
            lo, hi, n = stops[s], stops[s + 1], i - span * s
            out.append(bytes(lo[c] + int(n * (hi[c] - lo[c]) / span) for c in range(3)))
        return out
    if kind == "names":
        faint, start, mid, end = stops
        colours, rows = set(gradient(start, mid, end)) | set(gradient(faint, None, start)), range(h // 2, h)
    else:
        colours, rows = set(gradient(*stops[:3])) | set(gradient(*stops[3:])), range(h * 3 // 10)
    count = {}
    for y in rows:
        for x in range(w // 2, w):
            p = at(x, y)
            if p in colours: count[p] = count.get(p, 0) + 1
    def lum(p):
        v = [c / 255 for c in p]
        v = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in v]
        return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
    ratio = lambda p: (max(lum(p), lum(bg)) + 0.05) / (min(lum(p), lum(bg)) + 0.05)
    drawn = [p for p, n in count.items() if n >= 4]
    low = min(drawn, key=ratio, default=None)
    print("none" if low is None else "lowest=%s ratio=%.2f" % (low.hex(), int(ratio(low) * 100) / 100))
else:
    want = bytes.fromhex(sys.argv[2])
    l, r, t, b = map(int, sys.argv[3:7])
    lines = {"left": [col(x) for x in range(l)], "right": [col(w - 1 - x) for x in range(r)],
             "top": [row(y) for y in range(t)], "bottom": [row(h - 1 - y) for y in range(b)]}
    print(",".join(side for side, ls in lines.items() if any(s != {want} for s in ls)) or "none")
' "$@"
}

# tui_edges_band_other BG L R T B RRGGBB: `band` when each depth is above
# zero and the band's colour is not BG.
tui_edges_band_other() {
  [[ $# -eq 6 && $2 =~ ^[1-9][0-9]*$ && $3 =~ ^[1-9][0-9]*$ && $4 =~ ^[1-9][0-9]*$ && $5 =~ ^[1-9][0-9]*$ && $6 != "$1" ]] && echo band || echo "no-band:${*:2}"
}

tui_edges_refused() { if [[ -s $sandbox/tui-edges.refused ]]; then tr '\n' ';' <"$sandbox/tui-edges.refused"; echo; else echo none; fi; }

# tui_edges_slot NAME SLOT: package NAME's terminal colour SLOT, as rrggbb.
tui_edges_slot() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["slots"][sys.argv[2]].lstrip("#").lower())' "$repo/themes/$1/terminal.json" "$2"; }

# tui_edges_key FILE KEY: btop theme FILE's colour KEY, as rrggbb.
tui_edges_key() { sed -n "s/^theme\[$2\]=\"#\([0-9a-fA-F]\{6\}\)\"$/\L\1/p" "$1"; }

# tui_edges_readable KIND BG STOP...: `readable` when the KIND reading's
# lowest colour (names or cpu) reads at 4.5:1 or more on BG, else the
# reading.
tui_edges_readable() {
  local got
  got="$(tui_edges_read "$@")" || return
  if [[ $got =~ ^lowest=[0-9a-f]{6}\ ratio=([0-9]+)\.([0-9]{2})$ ]] && ((10#${BASH_REMATCH[1]}${BASH_REMATCH[2]} >= 450)); then
    echo readable
  else
    echo "$got"
  fi
}

tui_edges_launcher() { ipc shell lent | py_reply 'import json,sys; t=json.load(sys.stdin)["tui"]; print(json.dumps([t["launcher"], t["probing"]]))'; }

tui_edges_open() { # LABEL BG
  expect "$1: no TUI window is open" 0 tui_edges_windows
  expect "$1: the widget opens its flyout" ok ipc smoke invokeInstance "$(bar_key)" vgs.sysmon toggle ''
  expect_poll "$1: the System Monitor flyout is built" '"System Monitor"' ipc smoke readDescendant panel vgs.sysmon Pane title
  local see_all="See all processes"
  ! tree_has shell/plugins/vgs.sysmon/Panel.qml 'text: "See all"' || see_all="See all"
  click_item panel vgs.sysmon Button "$see_all" || { fail "$1: $see_all could not be clicked"; return 1; }
  expect_poll "$1: the floating TUI window maps" 1 tui_edges_windows
  expect "$1: the launcher refused no launch" none tui_edges_refused
  expect_poll "$1: btop runs" running tui_edges_running btop
  expect "$1: the flyout closes" ok ipc shell hide panel vgs.sysmon
  expect_poll "$1: btop draws with the applied main_bg #$2" drawn tui_edges_read drawn "$2"
}

tui_edges_close() { # LABEL
  local box address
  box="$(tui_edges_box)" || box=none
  read -r address _ <<<"$box"
  [[ $address == 0x* ]] || { fail "$1: the TUI window's address is unreadable: $box"; return 1; }
  expect "$1: a close dispatch aimed at the TUI window answers ok" ok hypr dispatch "hl.dsp.window.close({ window = \"address:$address\" })"
  expect_poll "$1: the TUI window is gone" 0 tui_edges_windows
  # Ghostty quits with its last window (quit-after-last-window-closed), so
  # the next launch starts a Ghostty that reads its configuration again.
  expect_poll "$1: Ghostty has quit" absent tui_edges_running ghostty
  expect_poll "$1: the core saw the run end" idle key_idle vgs.sysmon/btop
}

scene_tui-edges() { # MODE
  local mode="$1" tool real state="$home/.local/state/vgshell/theme" bg box band before_box status free used light key names cpu
  local light_dir="$home/.config/vgshell/themes/flexoki-light"
  for tool in xdg-terminal-exec ghostty btop; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      printf 'sandbox-shots: scene=tui-edges mode=%s status=not-measured missing=%s\n' "$mode" "$tool"
      unmeasured=$((unmeasured + 1))
      return 0
    fi
  done
  [[ ! -e $shim/btop ]] || { fail "tui-edges: the sysmon scenes' btop stand-in shadows btop"; return; }
  real="$(command -v xdg-terminal-exec)"
  [[ $real != "$tui_terminal" ]] || { fail "tui-edges: the host's xdg-terminal-exec resolves to the stand-in"; return; }
  {
    printf '#!/usr/bin/env bash\n'
    printf 'script=%q refused=%q\n' "$repo/shell/plugins/vgs.sysmon/tui/btop.sh" "$sandbox/tui-edges.refused"
    cat <<'EOF'
plugin="" at=""
args=("$@")
for ((i = 0; i + 1 < ${#args[@]}; i++)); do
  case ${args[i]} in
    --plugin) plugin="${args[i + 1]}" ;;
    --dir) at="${args[i + 1]}" ;;
  esac
done
[[ $plugin == vgs.sysmon && $at == /* && ${!#} == tui/btop.sh && -f $at/tui/btop.sh && ! -L $at/tui/btop.sh ]] &&
  cmp -s -- "$script" "$at/tui/btop.sh" || { printf '%s\n' "$*" >>"$refused"; exit 1; }
EOF
    printf 'exec %q "$@"\n' "$real"
  } >"$tui_terminal.next" && chmod 755 "$tui_terminal.next" && mv -f -- "$tui_terminal.next" "$tui_terminal" || { fail "tui-edges: the terminal launcher could not be put in place"; return; }
  printf 'com.mitchellh.ghostty.desktop\n' >"$home/.config/xdg-terminals.list"
  # Ghostty asks before it closes a window whose program still runs, which
  # would hold the close dispatch below.
  mkdir -p -- "$home/.config/ghostty"
  printf 'confirm-close-surface = false\n' >"$home/.config/ghostty/config"
  mkdir -p -- "$home/.config/btop"
  printf 'color_theme = "vgs"\ntheme_background = true\ntruecolor = true\nmem_graphs = false\n' >"$home/.config/btop/btop.conf"
  expect "System Monitor is enabled" ok ipc shell setPluginEnabled vgs.sysmon true
  expect "System Monitor is placed" ok ipc shell setPluginPlaced vgs.sysmon true
  expect_poll "System Monitor builds its widget" True record_exists vgs.sysmon
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  # The core probed for xdg-terminal-exec at its start, on the shell's PATH,
  # where the host's stood before any launcher was written.
  expect_poll "tui-edges: the core finds a terminal launcher" '["present", false]' tui_edges_launcher

  cp -R -- "$fixture_targets/btop" "$repo/themes/targets/btop"
  # Under the test-run marker the theme judge refuses every reload hook, so
  # an apply with a target ends partial (3) once the target's files are written.
  status=0; sandbox_vgshell theme apply vgs >/dev/null 2>&1 || status=$?
  expect "btop alone: vgs applies, its reload refused" 3 echo "$status"
  bg="$(sed -n 's/^theme\[main_bg\]="#\([0-9a-fA-F]*\)"$/\1/p' "$state/btop.theme" | tr 'A-F' 'a-f')"
  [[ $bg =~ ^[0-9a-f]{6}$ ]] || { fail "tui-edges: the applied btop.theme names no main_bg"; return; }
  expect "btop alone: Ghostty's theme is not written" absent tui_edges_file "$state/ghostty.conf"
  tui_edges_open "btop alone" "$bg" || return
  band="$(tui_edges_read band)"
  before_box="$(tui_edges_box)"
  printf 'sandbox-shots: tui-edges mode=%s case=btop-alone window=%s band=%s main_bg=%s\n' "$mode" "${before_box#* }" "$band" "$bg"
  read -r -a band <<<"$band"
  expect "btop alone: the band is a colour other than btop's" band tui_edges_band_other "$bg" "${band[@]}"
  expect "btop alone: every side holds a pixel other than btop's background" left,right,top,bottom tui_edges_read sides "$bg" "${band[@]:0:4}"
  take "tui-edges-$mode-btop-alone"
  tui_edges_close "btop alone" || return

  cp -R -- "$fixture_targets/ghostty" "$repo/themes/targets/ghostty"
  status=0; sandbox_vgshell theme apply vgs >/dev/null 2>&1 || status=$?
  expect "btop and Ghostty: vgs applies, their reloads refused" 3 echo "$status"
  expect "btop and Ghostty: Ghostty's background is btop's" "#$bg" sed -n 's/^background = \(#[0-9a-fA-F]*\)$/\L\1/p' "$state/ghostty.conf"
  expect "btop and Ghostty: Ghostty's configuration reads the theme" present tui_edges_file "$home/.config/ghostty/config.ghostty" "config-file = ?$state/ghostty.conf"
  tui_edges_open "btop and Ghostty" "$bg" || return
  box="$(tui_edges_box)"
  expect "btop and Ghostty: the window has the first window's size" "${before_box#* }" echo "${box#* }"
  printf 'sandbox-shots: tui-edges mode=%s case=btop-and-ghostty window=%s band=%s\n' "$mode" "${box#* }" "$(tui_edges_read band)"
  expect "btop and Ghostty: no side holds a pixel other than btop's background" none tui_edges_read sides "$bg" "${band[@]:0:4}"
  free="$(tui_edges_slot vgs color2)" || { fail "tui-edges: vgs names no terminal color2"; return; }
  expect_poll "btop and Ghostty: the Free meter is vgs's terminal.color2 #$free" held tui_edges_read meter "$free"
  printf 'sandbox-shots: tui-edges mode=%s case=btop-and-ghostty theme=vgs main_bg=%s free_meter=%s\n' "$mode" "$bg" "$free"
  take "tui-edges-$mode-btop-and-ghostty"
  tui_edges_close "btop and Ghostty" || return

  light="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["tokens"]["palette"]["background"].lstrip("#").lower())' "$repo/themes/catalog/flexoki-light/theme.json")" || { fail "tui-edges: flexoki-light names no palette.background"; return; }
  used="$(tui_edges_slot catalog/flexoki-light color1)" || { fail "tui-edges: flexoki-light names no terminal color1"; return; }
  rm -rf -- "${light_dir:?}"
  sandbox_vgshell theme install flexoki-light >/dev/null || { fail "tui-edges: flexoki-light does not install"; return; }
  status=0; sandbox_vgshell theme apply flexoki-light >/dev/null 2>&1 || status=$?
  expect "btop light: flexoki-light applies, its reloads refused" 3 echo "$status"
  expect "btop light: the applied main_bg is flexoki-light's palette.background" "$light" sed -n 's/^theme\[main_bg\]="#\([0-9a-fA-F]*\)"$/\L\1/p' "$state/btop.theme"
  tui_edges_open "btop light" "$light" || return
  expect_poll "btop light: the Used meter is flexoki-light's terminal.color1 #$used" held tui_edges_read meter "$used"
  names=("$light")
  for key in inactive_fg process_start process_mid process_end; do names+=("$(tui_edges_key "$state/btop.theme" "$key")"); done
  [[ ${names[*]} =~ ^[0-9a-f]{6}( [0-9a-f]{6}){4}$ ]] || { fail "tui-edges: the applied btop.theme lacks a process colour: ${names[*]}"; return; }
  expect_poll "btop light: every program name and MemB colour reads at 4.5:1 or more on main_bg" readable tui_edges_readable names "${names[@]}"
  cpu=("$light")
  for key in cpu_start cpu_mid cpu_end temp_start temp_mid temp_end; do cpu+=("$(tui_edges_key "$state/btop.theme" "$key")"); done
  [[ ${cpu[*]} =~ ^[0-9a-f]{6}( [0-9a-f]{6}){6}$ ]] || { fail "tui-edges: the applied btop.theme lacks a CPU or temperature colour: ${cpu[*]}"; return; }
  expect_poll "btop light: every per-core percentage and temperature colour reads at 4.5:1 or more on main_bg" readable tui_edges_readable cpu "${cpu[@]}"
  printf 'sandbox-shots: tui-edges mode=%s case=btop-flexoki-light theme=flexoki-light main_bg=%s used_meter=%s names=%s cpu=%s\n' "$mode" "$light" "$used" "$(tui_edges_read names "${names[@]}")" "$(tui_edges_read cpu "${cpu[@]}")"
  take "tui-edges-$mode-btop-flexoki-light"
  tui_edges_close "btop light" || return
  rm -rf -- "${light_dir:?}"

  rm -rf -- "${repo:?}/themes/targets/btop" "${repo:?}/themes/targets/ghostty"
  if [[ -f $tui_terminal_written ]]; then cp -- "$tui_terminal_written" "$tui_terminal"; else rm -f -- "$tui_terminal"; fi
  themes_restore "$mode" "the TUI edge shots"
}
