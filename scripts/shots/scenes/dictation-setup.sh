# Sourced by scripts/sandbox-shots.sh.

scene_dictation-setup_ships() { ships_plugin vgs.settings && { [[ -x $tree/bin/vgshell-dictation ]] || { [[ -n $rev ]] && ships_plugin vgs.voice; }; }; }

scene_dictation-setup() { # MODE
  local mode="$1" phase=after key=core/dictation-setup holder=acme.dictation
  local target_store
  if [[ ! -x $repo/bin/vgshell-dictation ]]; then
    phase=before key=vgs.voice/setup holder=vgs.voice
  fi
  # Other scenes prepare reload targets before this scene runs. Keep them
  # out of the gum-only apply, and restore them even when capture returns early.
  target_store="$(mktemp -d "$sandbox/dictation-setup-targets.XXXXXX")" || { fail "dictation-setup: target storage could not be made"; return; }
  if ! mv -- "$repo/themes/targets" "$target_store/targets"; then
    rmdir -- "$target_store"
    fail "dictation-setup: theme targets could not be held"
    return
  fi
  if [[ -e $shim/gum || -L $shim/gum ]]; then
    mv -- "$shim/gum" "$target_store/gum"
  fi
  if mkdir -- "$repo/themes/targets"; then
    dictation_setup_capture "$mode" "$phase" "$key" "$holder"
  else
    fail "dictation-setup: gum's target directory could not be made"
  fi
  expect "the setup holder disables" ok ipc shell setPluginEnabled "$holder" false
  expect_poll "the setup holder is gone" False record_exists "$holder"
  rm -f -- "$shim/gum" "$shim/voxtype" "$shim/wtype"
  if [[ -e $target_store/gum || -L $target_store/gum ]]; then
    mv -- "$target_store/gum" "$shim/gum"
  fi
  terminal_stand_in
  rm -rf -- "${repo:?}/themes/targets"
  mv -- "$target_store/targets" "$repo/themes/targets"
  rmdir -- "$target_store"
}

dictation_setup_capture() { # MODE PHASE KEY HOLDER
  local mode="$1" phase="$2" key="$3" holder="$4"
  local kitty_bin gum_bin bg fg theme_name
  kitty_bin="$(command -v kitty)" && gum_bin="$(command -v gum)" || { fail "dictation-setup: kitty or gum is missing"; return; }
  cp -- "$repo/scripts/smoke/fixtures/voxtype/voxtype" "$shim/voxtype"
  cp -- "$repo/scripts/smoke/fixtures/voxtype/wtype" "$shim/wtype"
  chmod 755 "$shim/voxtype" "$shim/wtype"
  rescan "the dictation setup stand-ins are scanned"
  shots_baseline_safety expect "the setup scene resolves only its voxtype stand-in" "$shim/voxtype" shell_resolves voxtype
  if [[ $phase == after ]]; then
    mkdir -p -- "$home/.config/vgshell/plugins/acme.dictation"
    cp -R -- "$fixtures/acme.dictation/." "$home/.config/vgshell/plugins/acme.dictation/"
    rescan "the setup holder is scanned"
  fi
  expect "the setup holder enables over stand-ins" ok ipc shell setPluginEnabled "$holder" true
  expect_poll "the setup holder is built" True record_exists "$holder"
  expect "the setup Settings window enables" ok ipc shell setPluginEnabled vgs.settings true
  expect_poll "the setup Settings window is built" True record_exists vgs.settings
  close_notices

  # Only gum is applied: terminal reload targets can signal host terminals.
  cp -RT -- "$fixture_targets/gum" "$repo/themes/targets/gum" || { fail "dictation-setup: gum's theme target is not copied"; return; }
  set_mode "$mode" || { fail "dictation-setup: the requested capture mode is not published"; return; }
  theme_name="$(ipc smoke themeName)" || { fail "dictation-setup: the theme is unreadable"; return; }
  if [[ $theme_name != vgs ]]; then
    mkdir -p -- "$home/.config/vgshell/themes/$theme_name"
    cp -- "$theme_file" "$home/.config/vgshell/themes/$theme_name/theme.json"
  fi
  sandbox_vgshell theme apply "$theme_name" >/dev/null || { fail "dictation-setup: gum's theme did not apply"; return; }
  bg="$(ipc smoke themeValue color.background)" fg="$(ipc smoke themeValue color.text)"
  python3 - "$bg" "$fg" "$sandbox/dictation-setup-kitty.conf" <<'PY' || { fail "dictation-setup: terminal colours are unreadable"; return; }
import json,sys
background,foreground=("#"+json.loads(v)[-6:] for v in sys.argv[1:3])
with open(sys.argv[3],"w") as out:
    out.write(f"background {background}\nforeground {foreground}\nconfirm_os_window_close 0\nshell_integration disabled\nenable_audio_bell no\n")
PY
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'marker=%q gum=%q\n' "$sandbox/dictation-setup-confirm" "$gum_bin"
    printf '[[ ${1:-} != confirm ]] || : >"$marker"\nexec "$gum" "$@"\n'
  } >"$shim/gum"
  chmod 755 "$shim/gum"
  rm -f -- "$sandbox/dictation-setup-confirm"
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'display_client=%q\n' "$sandbox/display-client"
    printf 'kitty=%q config=%q presenter=%q key=%q core=%q voice=%q\n' "$kitty_bin" "$sandbox/dictation-setup-kitty.conf" "$tui_self" "$key" "$core_vgshell" "$repo/shell/plugins/vgs.voice/tui/setup.sh"
    cat <<'EOF'
app_id="" title=""
while [[ $# -gt 0 && $1 != -- ]]; do
  case "$1" in --app-id=*) app_id="${1#*=}" ;; --title=*) title="${1#*=}" ;; *) exit 70 ;; esac
  shift
done
[[ $# -gt 0 ]] || exit 70
shift
[[ ${1:-} == "$presenter" && ${2:-} == present ]] || exit 70
run=("$@") plugin="" dir="" record=""
shift 2
while [[ $# -ge 2 && $1 != -- ]]; do
  case "$1" in --plugin) plugin="$2" ;; --dir) dir="$2" ;; --record) record="$2" ;; esac
  shift 2
done
[[ ${1:-} == -- && $record == "$key" ]] || exit 70
shift
if [[ $key == core/dictation-setup ]]; then
  [[ $# -eq 3 && $1 == "$core" && $2 == dictation && $3 == setup && -z $plugin && -z $dir ]] || exit 70
else
  [[ $# -eq 1 && $1 == tui/setup.sh && $plugin == vgs.voice && $dir == /* && -f $dir/tui/setup.sh && ! -L $dir/tui/setup.sh ]] || exit 70
  cmp -s -- "$voice" "$dir/tui/setup.sh" || exit 70
fi
# kitty's documented --class retains the core's floating size class.
# https://sw.kovidgoyal.net/kitty/invocation/
exec "$display_client" "$kitty" --config "$config" --class "$app_id" --title "$title" "${run[@]}"
EOF
  } >"$tui_terminal"
  chmod 755 "$tui_terminal"
  capture_terminal_ready
  expect "the setup Settings window opens" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the setup Settings window maps" 1 settings_count
  if [[ $phase == before ]]; then
    shots_baseline_safety expect "Voice's Set up opens" ok settings_open_tui vgs.voice setup
  else
    expect "the setup holder's page opens" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.dictation
    page_setup || { fail "dictation-setup: the setup steps did not open"; return; }
    local action=Button
    if "$has_setup_tab"; then action=RowAction; fi
    settings_press --type "$action" "Set up" || { fail "dictation-setup: Set up did not open"; return; }
  fi
  settings_close
  dictation_setup_confirm() { [[ -e $sandbox/dictation-setup-confirm ]] && echo asking || echo waiting; }
  expect_poll "the setup terminal asks for the model download" asking dictation_setup_confirm
  dictation_setup_windows() { hypr -j clients | py_reply 'import json,sys; print(sum(c["class"] == "org.vgs.tui" and c["mapped"] for c in json.load(sys.stdin)))'; }
  expect_poll "the floating setup terminal maps" 1 dictation_setup_windows
  dictation_setup_floating() { hypr -j clients | py_reply 'import json,sys; c=[c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui" and c["mapped"]]; print(str(len(c)==1 and c[0]["floating"]).lower())'; }
  expect "the setup terminal floats" true dictation_setup_floating
  park_pointer
  take_posed "dictation-setup-$mode-$phase-confirm"
  local address
  address="$(hypr -j clients | py_reply 'import json,sys; c=[c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui" and c["mapped"]]; print(c[0]["address"] if len(c)==1 else "none")')"
  [[ $address == 0x* ]] || { fail "dictation-setup: the floating terminal is unreadable"; return; }
  expect "the setup terminal closes before any download" ok hypr dispatch "hl.dsp.window.close({ window = \"address:$address\" })"
  expect_poll "the core sees the closed setup run" idle key_idle "$key"
}
