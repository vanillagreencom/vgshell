# Sourced by scripts/sandbox-shots.sh.

scene_panels_ships() { ships_plugin vgs.agent-warden vgs.updates vgs.themes; }

scene_panels_order() { echo 7; }

scene_panels_setup() {
      # The warden reads a fresh status from its runtime dir, with a vsys
      # whose summary names one warning and a notify-send that sends
      # nothing; the updates service reads the planted snapshot, checked
      # now, so no check runs while it is younger than the interval. The
      # requirement notice Updates raises closes before the desktop sample,
      # which its scrim would cover.
      printf '#!/usr/bin/env bash\nexit 0\n' >"$shim/notify-send"
      cat >"$shim/vsys" <<'SH'
#!/usr/bin/env bash
[[ "$*" == "--once --summary" ]] || exit 0
printf '%s\n' '{"schema": "vsys.summary.v2", "time": 1, "verdict": [{"cause": "memory-high", "level": "warn", "subject": "/agents.slice", "title": "1 group is near the memory threshold", "processes": [{"pid": 4242, "name": "node"}, {"pid": 4243, "name": "bash"}], "open": []}], "meters": [], "errors": []}'
SH
      chmod 755 "$shim/notify-send" "$shim/vsys"
      mkdir -p -- "$warden_dir"
      warden_put calm 0 >/dev/null || fail "writing the warden's calm status failed"
      updates_snapshot_plant
      tree_rescan "the panels' stand-ins are scanned"
      for id in vgs.agent-warden vgs.updates; do
        expect "enabling $id is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built" True record_exists "$id"
      done
      expect_poll "the updates service reads the planted snapshot" 6 updates_pending
      expect "the updates service runs no check" False updates_checking
      close_notices
      expect "enabling vgs.themes for its panel is allowed" ok ipc shell setPluginEnabled vgs.themes true
}

scene_panels_init() {
  themes_installed=flexoki-light
  themes_installed_dir="$home/.config/vgshell/themes/$themes_installed"
  themes_gate="$sandbox/shots-themes-gate"
  themes_answer="$sandbox/shots-themes-answer"
  themes_failed='{"state":"partial","shell":"unchanged","targets":[{"name":"kitty","state":"failed","reason":"placeholder"}],"theme":"vgs","reason":null}'
  themes_quiet='{"state":"ok","shell":"unchanged","targets":[],"theme":"vgs","reason":null}'
  declare -gA themes_panel_reference=() themes_panel_first=()
  return 0
}

scene_panels() { # MODE
  warden_status calm warn
  bar_widget_reveal vgs.agent-warden || fail "the shield could not be revealed"
  click_in vgs:bar "$(bar_key)" vgs.agent-warden BarItem "Agent Warden" || fail "the click on the shield failed"
  expect_poll "the shield opens the warden's panel" True warden_panel_lines
  park_pointer
  take "panels-$1-warden-calm"
  warden_status holding-off danger
  take "panels-$1-warden-problem"
  hover_on "the pointer rests on the panel's Open vsys" panel vgs.agent-warden Button "Open vsys" && take_posed "panels-$1-warden-hover"
  park_pointer
  expect "the warden's panel hides" ok ipc shell hide panel vgs.agent-warden
  expect_poll "the warden's panel is gone" absent warden_panel_texts
  warden_status calm warn
  bar_widget_reveal vgs.updates || fail "the updates widget could not be revealed"
  click_centre "$(bar_key)" vgs.updates || fail "the click on the updates widget failed"
  expect_poll "the widget opens the Updates window" open updates_window
  park_pointer
  take "panels-$1-updates"
  click_in window:Updates window vgs.updates "$disclosure_row" System || fail "the click on the window's System row failed"
  park_pointer
  take "panels-$1-updates-open"
  # The open System row pushes VGS below the fold of a window at its cap
  # (OverlayState.windowRoom).
  [[ $(ipc smoke revealText window vgs.updates "$disclosure_row" VGS) =~ ^[0-9.]+$|^unscrolled$ ]] || fail "the window's VGS row was not revealed"
  hover_on "the pointer rests on the window's VGS row" window vgs.updates "$disclosure_row" VGS window:Updates && take_posed "panels-$1-updates-hover"
  park_pointer
  expect "the Updates window hides" ok ipc shell hide window vgs.updates
  expect_poll "the Updates window is gone" closed updates_window
  expect "the window started no check" False updates_checking
  scene_themes_panel "$1"
}

themes_panel_listed() { ipc smoke readInstance panel vgs.themes catalogEntries | py_reply 'import json,sys; t=sys.stdin.read(); print(t.startswith("[") and len(json.loads(t)) > 0)'; }

themes_panel_shown() {
  ipc_visibility open closed smoke readInstance panel vgs.themes packages
}

# The state of the last apply result the panel draws, or `applying` or
# `none`.
themes_panel_result() { ipc smoke readInstance panel vgs.themes last | py_reply 'import json,sys; l=json.load(sys.stdin); r=l["result"]; print("applying" if l["applying"] else "none" if r is None else r["state"])'; }

# The core's retained list, which the panel copies when it opens: whether
# it accepts the installed light package, and the theme file's package and
# whether it is modified, as `NAME MODIFIED`; and the catalog's install
# flag for that package.
themes_listed_installed() { ipc smoke readInstance service vgs.themes listing | py_reply 'import json,sys; l=json.load(sys.stdin); print(l is not None and any(p["name"] == sys.argv[1] and p["state"] == "ok" for p in l["packages"]))' "$themes_installed"; }

themes_listed_file() { ipc smoke readInstance service vgs.themes listing | py_reply 'import json,sys; l=json.load(sys.stdin); print("none" if l is None else "%s %s" % (l["file"]["name"], json.dumps(l["file"]["modified"])))'; }

themes_catalog_installed() { ipc smoke readInstance service vgs.themes catalog | py_reply 'import json,sys; e=json.load(sys.stdin)["entries"] or []; print(any(x["name"] == sys.argv[1] and x["installed"] for x in e))' "$themes_installed"; }

# The badge of the displayed theme's rows in the captured tree.
themes_panel_badge() {
  if tree_has shell/plugins/vgs.themes/ThemeRow.qml 'text: "In use"'; then echo "In use"; else echo Displayed; fi
}

# The panel's digest: each ThemeRow's visible texts, its name, secondary
# line, badges, action and lines, in tree order, themes_panel_badge dropped.
themes_panel_state() { ipc smoke itemTexts panel vgs.themes ThemeRow | py_reply 'import json,sys; print(json.dumps([[t for t in row if t != sys.argv[1]] for row in json.load(sys.stdin)], ensure_ascii=False))' "$(themes_panel_badge)"; }

# `ok` when the rows that draw themes_panel_badge are exactly the rows named after
# the published theme, at least one; else the names of the rows that do.
themes_panel_displayed() {
  local name
  name="$(ipc smoke themeName)" || return 1
  ipc smoke itemTexts panel vgs.themes ThemeRow | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if r]
shown = [r[0] for r in rows if sys.argv[2] in r]
print("ok" if shown and shown == [r[0] for r in rows if r[0] == sys.argv[1]] else "displayed=" + json.dumps(shown))' "$name" "$(themes_panel_badge)"
}

# `ok` once the panel lists its catalog, reads the theme file unmodified
# and marks the published theme's rows with themes_panel_badge; else what it lacks.
themes_panel_settled() {
  local listed file
  listed="$(themes_panel_listed)" || return 1
  [[ $listed == True ]] || { echo "catalog-listed=$listed"; return 0; }
  file="$(ipc smoke readInstance panel vgs.themes file | py_reply 'import json,sys; f=json.load(sys.stdin); print("unmodified" if f is not None and f["modified"] is False else "file=" + json.dumps(f))')" || return 1
  [[ $file == unmodified ]] || { echo "$file"; return 0; }
  themes_panel_displayed
}

# themes_panel_compare MODE STAGE: in a dark or light mode, the first one
# the run takes records STAGE's digest once the panel has settled, and
# every later one must draw that digest.
themes_panel_compare() {
  local base="${1%-narrow}" digest
  [[ $base == dark || $base == light ]] || return 0
  if [[ -z ${themes_panel_first[$2]:-} ]]; then
    expect_poll "the themes panel has settled for its $2 reference ($1)" ok themes_panel_settled
    if digest="$(themes_panel_state)"; then
      themes_panel_reference[$2]="$digest"
      themes_panel_first[$2]="$1"
    else
      fail "the themes panel's $2 rows are unreadable ($1): $digest"
    fi
  else
    expect_poll "the themes panel shows the same rows, badges and messages as the ${themes_panel_first[$2]} pass at its $2 ($1)" "${themes_panel_reference[$2]}" themes_panel_state
    expect "the themes panel marks the published theme's rows in use at its $2 ($1)" ok themes_panel_displayed
  fi
}

# themes_answer_write CODE RESULT: the stand-in's answer to the next apply.
themes_answer_write() {
  printf '%s\n%s\n' "$1" "$2" >"$themes_answer.tmp" && mv -T -- "$themes_answer.tmp" "$themes_answer"
}

themes_stand_in() {
  cp -p -- "$repo/bin/vgshell" "$repo/bin/vgshell.real" || return 1
  cat >"$repo/bin/vgshell.next" <<SH || return 1
#!/usr/bin/env bash
if [[ \${1:-} == theme && \${2:-} == apply ]]; then
  # A stalled capture must never release a result on its own.
  SECONDS=0
  while [[ ! -e $(printf %q "$themes_gate") ]]; do
    (( SECONDS < 120 )) || { echo "themes: apply gate was not released" >&2; exit 1; }
    sleep 0.05
  done
  { IFS= read -r code && IFS= read -r answer; } <$(printf %q "$themes_answer") || exit 1
  printf '%s\n' "\$answer"
  exit "\$code"
fi
exec $(printf %q "$repo/bin/vgshell.real") "\$@"
SH
  chmod 755 -- "$repo/bin/vgshell.next" && mv -T -- "$repo/bin/vgshell.next" "$repo/bin/vgshell"
}

scene_themes_panel() { # MODE
  local base="${1%-narrow}" name
  mkdir -p -- "$themes_mismatch"
  printf '%s\n' '{ "schemaVersion": 1, "name": "other", "tokens": {} }' >"$themes_mismatch/theme.json"
  rm -rf -- "${themes_installed_dir:?}"
  # The runner's install writes the catalog marker the catalog reads the
  # package installed by.
  sandbox_vgshell theme install "$themes_installed" >/dev/null || fail "$themes_installed installs for the themes panel"
  if [[ $base == dark ]]; then
    { cp -- "$repo/themes/vgs/theme.json" "$theme_file.tmp" && mv -T -- "$theme_file.tmp" "$theme_file"; } || fail "the shipped vgs theme file could not be written for the themes panel"
  fi
  # The service reads its sources for a change only while a browser view
  # is open, so the scene asks it to read the install and the theme file.
  expect "the themes service reads its sources for the themes panel ($1)" ok ipc vgs.themes invoke refresh-browser-data ''
  expect_poll "the theme list accepts the installed $themes_installed for the themes panel ($1)" True themes_listed_installed
  expect_poll "the catalog reads $themes_installed installed for the themes panel ($1)" True themes_catalog_installed
  if [[ $base == dark || $base == light ]]; then
    if name="$(ipc smoke themeName)"; then
      expect_poll "the theme list reads the $name theme file unmodified for the themes panel ($1)" "$name false" themes_listed_file
    else
      fail "the published theme's name is unreadable for the themes panel ($1)"
    fi
  fi
  expect "the unanchored themes panel summons" ok ipc shell summon panel vgs.themes '{}'
  expect_poll "the themes panel lists its catalog" True themes_panel_listed
  ipc smoke scrollTo panel vgs.themes 0 >/dev/null || fail "the themes panel did not scroll to its top for its initial image"
  themes_panel_compare "$1" top
  park_pointer
  take "panels-$1-themes"
  ipc smoke revealText panel vgs.themes NavigationRow vgs >/dev/null || fail "the themes panel did not reveal its vgs row for the hover"
  hover_on "the pointer rests on the themes panel's vgs row" panel vgs.themes NavigationRow vgs && take_posed "panels-$1-themes-catalog"
  park_pointer
  ipc smoke scrollTo panel vgs.themes 100000 >/dev/null || fail "the themes panel did not scroll to its catalog"
  take "panels-$1-themes-catalog-overview"
  ipc smoke scrollTo panel vgs.themes 0 >/dev/null || fail "the themes panel did not scroll to its top"
  rm -f -- "$themes_gate"
  { themes_answer_write 3 "$themes_failed" && themes_stand_in; } || fail "the themes panel's stand-in runner could not be written"
  click_in vgs:panel panel vgs.themes NavigationRow vgs || fail "the click on the themes panel's vgs row failed"
  shots_baseline_safety expect_poll "the themes panel shows the held apply" applying themes_panel_result
  take "panels-$1-themes-applying"
  shots_baseline_safety expect "the apply is still held after capture" applying themes_panel_result
  touch -- "$themes_gate" || fail "the themes apply gate could not be released"
  shots_baseline_safety expect_poll "the themes panel shows the partial result" partial themes_panel_result
  themes_panel_compare "$1" failure
  take "panels-$1-themes-failure"
  themes_answer_write 0 "$themes_quiet" || fail "the themes panel's quiet answer could not be written"
  click_in vgs:panel panel vgs.themes NavigationRow vgs || fail "the click that clears the themes panel's result failed"
  expect_poll "the themes panel's last result is the quiet one, which draws no line" ok themes_panel_result
  mv -T -- "$repo/bin/vgshell.real" "$repo/bin/vgshell" || fail "the real runner could not be restored"
  rm -f -- "$themes_gate" "$themes_answer"
  expect "the themes panel hides" ok ipc shell hide panel vgs.themes
  expect_poll "the themes panel is gone" closed themes_panel_shown
  rm -rf -- "${themes_mismatch:?}" "${themes_installed_dir:?}"
  # Later scenes read the run's own theme file again.
  [[ $base != dark ]] || set_mode "$base"
}
