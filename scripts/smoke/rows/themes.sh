# The theme capability, driven through the fixture service and read back
# from what its callbacks received, from its `shell.theme` members, from
# Theme itself and from the core's lending record. The row starts at the
# defaults, with no theme file; the first apply is the vgs package all the
# same.
# `done` can run before ThemeSource reloads the file, so `current` and
# `revision` are polled after it. A later block installs a copy of the
# catalog's flexoki-light, a light package, applies it and reads one colour
# of each gallery section back as a property, then applies vgs so later
# rows start from the defaults. The vgs.themes
# block, its watch count block and its wallpaper block follow, each
# delimited by its own markers.
# loads: scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: bin/lib/theme-* -- a load past a process the row runs, or a copy
# loads: scripts/smoke/mutate.py scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan shell/plugins/vgs.themes/* -- the control publisher copies the plugin before it runs the mutator and its readers
# loads: shell/plugins/vgs.settings/* -- the reopen control publisher copies the Settings plugin
# loads: shell/Hosts/BarHost.qml shell/shell.qml -- a startup file the row observes
# loads: themes/* -- theme package data the row applies by name
set -euo pipefail
# A theme document that is not JSON is refused with its parse error.
expected_errors+=('theme: refused: document reason=not-json JSON[.]parse: Parse error file=.*theme[.]json')
leak_plugin_setup vgs.themes true || { fail "themes: fixture precondition failed"; return 1; }
installed="$home/.config/vgshell/themes"
# What the fixture's last apply callback received: state, shell, theme and
# reason, a null reason printed as None.
applied() { read_service themeApplied | py_reply 'import json,sys; r=json.loads(json.load(sys.stdin)); print(r["state"], r["shell"], r["theme"], r["reason"])'; }
# The [name, state, reason] rows of that result's targets whose name starts
# with PREFIX.
applied_targets() { read_service themeApplied | py_reply 'import json,sys; r=json.loads(json.load(sys.stdin)); print(json.dumps([[t["name"], t["state"], t["reason"]] for t in r["targets"] if t["name"].startswith(sys.argv[1])]))' "$1"; }
# What the fixture's last list callback received: `packages` as
# [name, source, state, reason] rows, `current` the rows marked current,
# `file` its state, name and modified flag, `reason` the list's own.
listed() {
  read_service themeListed | py_reply '
import json, sys
r = json.loads(json.load(sys.stdin))
part = sys.argv[1]
if part == "packages": print(json.dumps(sorted([p["name"], p["source"], p["state"], p["reason"]] for p in r["packages"])))
elif part == "current": print(json.dumps(sorted(p["name"] for p in r["packages"] if p["current"])))
elif part == "file": print(r["file"]["state"], r["file"]["name"], r["file"]["modified"])
else: print(r["reason"])' "$1"
}
applies() { read_service themeApplies; }
lists() { read_service themeLists; }
theme_member() { probe theme "$1"; }
last_part() { probe theme last | py_reply 'import json,sys; v=json.load(sys.stdin)
for k in sys.argv[1].split("."): v=v.get(k) if isinstance(v, dict) else None
print(json.dumps(v))' "$1"; }
swatch_accent() { probe theme "swatch=$1" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["accent"]))'; }
revision_rose() { local now; now="$(theme_member revision)" && [[ $now -gt $revision_before ]] && echo rose || echo same; }
# The sandbox copy's vgshell runs BODY for a theme command and the real
# runner for everything else, so the rows' own ipc calls keep working.
theme_core_restore=false
theme_runner_backup=""
theme_control_module=""
theme_live_source=""
theme_live_backup=""
theme_settings_module=""
theme_browser_target=""
theme_browser_writer=""
theme_browser_writer_owned=false
theme_browser_run_held=false
themes_publish_control() {
  [[ -z $theme_control_module ]] && mkdir -p -- "$home/.config/vgshell/plugins" &&
    publish_plugin_control "$1" vgs.themes theme_control_module ||
    { fail "themes: the $1 control could not be published"; return 1; }
}
themes_release_control() {
  [[ -n $theme_control_module ]] || return 0
  release_plugin_control vgs.themes "$theme_control_module" || return
  theme_control_module=""
}
restore_theme_source() {
  [[ -n $theme_live_source ]] || return 0
  cp -p -- "$theme_live_backup" "$theme_live_source.tmp" && mv -T -- "$theme_live_source.tmp" "$theme_live_source" || return
  theme_live_source=""
}
publish_theme_source() { # TARGET CHECKPOINT CONTROL
  [[ -z $theme_live_source && -f $2 ]] || return 1
  theme_live_backup="$2"
  theme_live_source="$1"
  cp -p -- "$3" "$theme_live_source.tmp" && mv -T -- "$theme_live_source.tmp" "$theme_live_source"
}
restore_theme_settings_copy() {
  [[ -n $theme_settings_module ]] || return 0
  release_plugin_control vgs.settings "$theme_settings_module" || return
  theme_settings_module=""
}
restore_theme_browser_target() {
  [[ -n $theme_browser_target ]] || return 0
  rm -r -- "$theme_browser_target" || return
  theme_browser_target=""
}
install_theme_browser_writer() {
  if [[ -z $theme_browser_writer ]]; then
    theme_browser_writer="$(mktemp "$sandbox/theme-browser-writer.XXXXXX")" || return
    printf '#!/bin/sh\nexit 0\n' >"$theme_browser_writer" && chmod 755 "$theme_browser_writer" || return
  fi
  ln -T -- "$theme_browser_writer" "$shim/vgshell-browser-policy" || return
  theme_browser_writer_owned=true
}
restore_theme_browser_writer() {
  [[ $theme_browser_writer_owned == true ]] || return 0
  [[ "$shim/vgshell-browser-policy" -ef $theme_browser_writer ]] && unlink -- "$shim/vgshell-browser-policy" || return
  theme_browser_writer_owned=false
}
restore_vgshell() {
  if [[ -n $theme_runner_backup ]]; then
    mv -T -- "$theme_runner_backup" "$repo/bin/vgshell" || return
    theme_runner_backup=""
  fi
}
restore_theme_row() {
  local status=0
  themes_release_control || status=1
  restore_theme_source || status=1
  restore_theme_settings_copy || status=1
  restore_theme_browser_writer || status=1
  restore_theme_browser_target || status=1
  if [[ $theme_browser_run_held == true ]]; then release_runs || status=1; fi
  restore_vgshell || status=1
  if [[ $theme_core_restore == true ]]; then restore_theme_core_config || status=1; fi
  return "$status"
}
smoke_row_abandon=(restore_theme_row)
stand_in_vgshell() {
  local backup next status
  if [[ -z $theme_runner_backup ]]; then
    backup="$(mktemp "$repo/bin/vgshell.real.XXXXXX")" || return
    if cp -p -- "$repo/bin/vgshell" "$backup"; then
      theme_runner_backup="$backup"
    else
      status=$?
      rm -f -- "${backup:?}"
      return "$status"
    fi
  fi
  next="$(mktemp "$repo/bin/vgshell.next.XXXXXX")" || return
  if printf '#!/usr/bin/env bash\nif [[ ${1:-} == theme ]]; then\n%s\nfi\nexec %q "$@"\n' "$1" "$theme_runner_backup" >"$next" \
      && chmod 755 -- "$next" && mv -T -- "$next" "$repo/bin/vgshell"; then
    return 0
  else
    status=$?
    rm -f -- "${next:?}"
    return "$status"
  fi
}

theme_runner_snapshot_control() (
  unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
  local mode="$1" control real_cp status=0
  real_cp="$(command -v cp)" || return
  control="$(mktemp -d "$sandbox/theme-runner-control.XXXXXX")" || return
  trap 'rm -rf -- "${control:?}"' EXIT
  repo="$control/repo"
  mkdir -p -- "$repo/bin" "$control/stubs"
  printf '#!/usr/bin/env bash\nprintf "original\\n"\n' >"$repo/bin/vgshell"
  chmod 755 -- "$repo/bin/vgshell"
  cat >"$control/stubs/cp" <<'SH'
#!/usr/bin/env bash
if [[ $THEME_SNAPSHOT_MODE == copy-fails ]]; then
  printf 'partial\n' >"${@: -1}"
  exit 23
fi
exec "$THEME_SNAPSHOT_CP" "$@"
SH
  chmod 755 -- "$control/stubs/cp"
  export THEME_SNAPSHOT_MODE="$mode" THEME_SNAPSHOT_CP="$real_cp"
  export PATH="$control/stubs:$PATH"
  theme_runner_backup=""
  stand_in_vgshell 'echo stand-in; exit 0' || status=$?
  if [[ $mode == copy-fails ]]; then
    [[ $status == 23 && -z $theme_runner_backup ]] || return 1
  else
    [[ $status == 0 && -n $theme_runner_backup ]] || return 1
    [[ $("$repo/bin/vgshell" theme) == stand-in ]] || return 1
    stand_in_vgshell 'echo replacement; exit 0' || return
    [[ $("$repo/bin/vgshell" theme) == replacement ]] || return 1
  fi
  restore_vgshell
  [[ $("$repo/bin/vgshell" theme) == original && -z $theme_runner_backup ]] || return 1
  echo restored
)
for theme_snapshot_mode in copy-fails copy-succeeds; do
  expect "the runner snapshot $theme_snapshot_mode preserves the original" restored theme_runner_snapshot_control "$theme_snapshot_mode"
done

# Preserve the fixture placements and plugin enablement for the panel block.
cp -p -- "$home/.config/vgshell/shell.json" "$sandbox/theme-core-shell.json"
restore_theme_core_config() {
  cp -p -- "$sandbox/theme-core-shell.json" "$home/.config/vgshell/shell.json.next"
  mv -T -- "$home/.config/vgshell/shell.json.next" "$home/.config/vgshell/shell.json"
  expect "the shell reads the restored configuration" ok ipc shell reloadConfig
  expect_poll "the shell has read the restored configuration" true ipc smoke configSettled
}
# A failed command ends the row before the restore below; smoke_row then
# runs it, so the rows after this one read the preserved configuration.
theme_core_restore=true
expect "enabling the fixture for the theme rows is allowed" ok ipc shell setPluginEnabled acme.probe true
expect_poll "the fixture service is back for the theme rows" True service_built
expect_poll "the rebuilt fixture has applied nothing" 0 applies

# These core queue and waiter assertions exercise the fixture alone. The
# retained browser service normally refreshes behind theme publications.
expect "the browser service pauses during core queue assertions" ok ipc shell setPluginEnabled vgs.themes false
expect "browser refreshes settle before core queue assertions" idle theme_idle

revision_before="$(theme_member revision)"
expect "the fixture applies the vgs package" ok probe theme-apply vgs
expect_poll "the vgs apply's result reaches the fixture" 1 applies
expect "the vgs apply wrote the shell's file" "applied applied vgs None" applied
expect "the sandbox copy ships no target, so no hook reaches a host application" '[]' applied_targets ""
expect_poll "current follows the vgs apply" '"vgs"' theme_member current
expect_poll "revision rose after the vgs apply" rose revision_rose
expect "last holds the vgs result with no apply running" '"applied"' last_part result.state

mkdir -p -- "$installed/smoke" "$installed/mismatch"
printf '%s\n' '{ "schemaVersion": 1, "name": "smoke", "tokens": { "palette": { "accent": "#12ab34" } } }' >"$installed/smoke/theme.json"
printf '%s\n' '{ "schemaVersion": 1, "name": "other", "tokens": {} }' >"$installed/mismatch/theme.json"
expect "the fixture asks for the list" ok probe theme-list
expect_poll "the list reaches the fixture" 1 lists
expect "the list names every package with its source and state" '[["mismatch", "installed", "refused", "name-mismatch"], ["smoke", "installed", "ok", null], ["vgs", "shipped", "ok", null]]' listed packages
expect "the list marks the vgs package current" '["vgs"]' listed current
expect "the list reads the file loaded and unmodified" "loaded vgs False" listed file
expect "modified follows the last list" false theme_member modified
expect "fileState follows the shell's file" '"loaded"' theme_member fileState
expect "a swatch is the package's palette, alpha first" '"#ff12ab34"' swatch_accent smoke
expect "a refused package has no swatch" null theme_member swatch=mismatch
expect "an unknown package has no swatch" null theme_member swatch=nosuch

revision_before="$(theme_member revision)"
expect "the fixture applies an installed package" ok probe theme-apply smoke
expect_poll "the installed package's result reaches the fixture" 2 applies
expect "the installed package's apply wrote the shell's file" "applied applied smoke None" applied
expect_poll "current follows the installed package" '"smoke"' theme_member current
expect_poll "revision rose after the installed package's apply" rose revision_rose
expect "the shell draws the installed package's accent" '"#ff12ab34"' ipc smoke themeValue palette.accent
expect "applying the same package again is accepted" ok probe theme-apply smoke
expect_poll "the repeat apply's result reaches the fixture" 3 applies
expect "the repeat apply leaves the file unchanged" "unchanged unchanged smoke None" applied
# The runner refuses an unknown package with exit 1 and its JSON result.
expect "an unknown package's apply is accepted" ok probe theme-apply nosuch
expect_poll "the unknown package's result reaches the fixture" 4 applies
expect "the refusal's output is the result, not discarded" "failed unchanged nosuch unknown" applied
expect "a malformed name is refused at once" 'refused: theme="../x" reason=malformed-name' probe theme-apply ../x
expect "a malformed name queues nothing" '[]' theme_jobs

# A real partial apply: two fixture targets in the sandbox copy, which ships
# no target of its own, always detected, one naming no token. The shell takes the
# theme, the other target lands, and the result and its exit 3 reach the
# fixture whole.
fixture_targets="$repo/themes/targets"
fixture_target() { # NAME TEMPLATE_TEXT [RUNS_CODE]
  mkdir -p -- "$fixture_targets/$1"
  printf '{ "app": "%s", "runsCode": %s, "encoder": "hex8", "files": [{ "template": "%s.conf", "destination": "%s.conf" }], "detect": [], "wiring": { "file": "%s/%s.conf", "line": "include=@{state}/%s.conf", "create": true }, "reload": null }\n' "$1" "${3:-false}" "$1" "$1" "$1" "$1" "$1" >"$fixture_targets/$1/target.json"
  printf '%s\n' "$2" >"$fixture_targets/$1/$1.conf"
}
fixture_target smoke-fails 'accent=@{palette.nope}'
fixture_target smoke-lands 'accent=@{palette.accent}'
expect "an apply a fixture target fails in is accepted" ok probe theme-apply vgs
expect_poll "the partial result reaches the fixture" 5 applies
expect "the shell takes the theme in a partial apply" "partial applied vgs None" applied
expect "the partial result names each fixture target's state" '[["smoke-fails", "failed", "placeholder"], ["smoke-lands", "written", null]]' applied_targets smoke-
expect "last holds the partial result" '"partial"' last_part result.state
expect "the landed fixture target's file is rendered into the state directory" "accent=ff5a36ff" cat "$home/.local/state/vgshell/theme/smoke-lands.conf"
expect "the landed fixture target's include line is wired" "include=$home/.local/state/vgshell/theme/smoke-lands.conf" cat "$home/.config/smoke-lands/smoke-lands.conf"
rm -r -- "$fixture_targets/smoke-fails" "$fixture_targets/smoke-lands"

write_theme '{ "schemaVersion": 1, "name": "smoke", "tokens": { "palette": { "accent": "#12ab35" } } }'
expect_poll "the shell takes a hand edit" '"#ff12ab35"' ipc smoke themeValue palette.accent
expect "the fixture lists after the hand edit" ok probe theme-list
expect_poll "the second list reaches the fixture" 2 lists
expect "a hand edit is modified" true theme_member modified
write_theme '{ nope'
expect_poll "fileState follows a refused edit" '"refused"' theme_member fileState
expect "a refused edit keeps current" '"smoke"' theme_member current

# The gate holds a theme command until the row creates it, polling every
# 50 ms for at most 10 s, so the apply is still running while the row
# reads it, and the instance that asked is destroyed under it.
gate="$sandbox/theme-gate"
stand_in_vgshell "for _ in \$(seq 1 200); do [[ -e $(printf %q "$gate") ]] && break; sleep 0.05; done"
expect "an apply starts behind the gate" ok probe theme-apply vgs
expect "a second apply while one runs is refused at once" "refused: theme=smoke reason=busy" probe theme-apply smoke
expect "a list asked for during the apply is accepted" ok probe theme-list
expect "last names the running apply" '"vgs"' last_part applying
expect "the lending record holds both jobs with the fixture waiting on each" '[["apply", "vgs", 1], ["list", null, 1]]' theme_jobs
expect "disabling the fixture during the apply is allowed" ok ipc shell setPluginEnabled acme.probe false
expect_poll "the destroyed instance's callbacks are dropped" '[["apply", "vgs", 0], ["list", null, 0]]' theme_jobs
touch -- "$gate"
expect_poll "the apply and the list complete without their instance" '[]' theme_jobs
expect "the core kept the result" '"applied"' lent theme.last.result.state
expect "re-enabling the fixture is allowed" ok ipc shell setPluginEnabled acme.probe true
expect_poll "the fixture service is rebuilt" True service_built
expect_poll "the rebuilt instance reads the result from last" '"applied"' last_part result.state
expect "the result in last names the apply" '"vgs"' last_part result.theme
expect "the rebuilt instance received no callback" 0 applies
expect_poll "current follows the apply that outlived its instance" '"vgs"' theme_member current

expected_errors+=('theme: vgshell theme apply reason=output-unreadable name=smoke exit=2 ' 'theme: vgshell theme list reason=output-unreadable exit=2 ')
stand_in_vgshell 'echo "no result"; exit 2'
expect "an apply whose runner prints no result is accepted" ok probe theme-apply smoke
expect_poll "the unreadable apply reaches the fixture" 1 applies
expect "an apply with no result is a failed shell with its reason" "failed failed smoke output-unreadable" applied
expect "a list whose runner prints no result is accepted" ok probe theme-list
expect_poll "the unreadable list reaches the fixture" 1 lists
expect "a list with no result carries its reason" output-unreadable listed reason
expect "a failed list leaves no modified answer" null theme_member modified
expect "a failed list leaves no swatch" null theme_member swatch=smoke

# A runner that cannot start: the rows reach the shell through qs itself,
# since the sandbox's vgshell is the file that cannot start.
qs_call() { "${shell_env[@]}" qs ipc --pid "$shell_qs_pid" call "$@" 2>>"$sandbox/ipc.log" | tail -n 1; }
expected_errors+=('theme: vgshell theme apply reason=start-failed name=smoke')
chmod 000 -- "$repo/bin/vgshell"
expect "an apply whose runner cannot start is accepted" ok qs_call acme.probe invoke theme-apply smoke
expect_poll "the failed start reaches the fixture" 2 qs_call smoke readInstance service acme.probe themeApplies
chmod 755 -- "$repo/bin/vgshell"
expect "a failed start is a failed shell with its reason" "failed failed smoke start-failed" applied
expect_log "the failed start is logged" 1 'theme: vgshell theme apply reason=start-failed name=smoke'
expect "no job waits after a failed start" '[]' theme_jobs

restore_vgshell
expect "the fixture applies vgs with the real runner again" ok probe theme-apply vgs
expect_poll "the last apply's result reaches the fixture" 3 applies
expect "the vgs package is applied again" "unchanged unchanged vgs None" applied

# The catalog's flexoki-light, a light package installed as a copy of its
# catalog files, restyles every section of the gallery, not the bar alone.
# Each section's example is read back as a property, never a drawn frame,
# and compared with the token the shell's own judge resolves from the
# package file under node, which must differ from the vgs default, so a
# read that always matches fails. vgs is applied after it and the copy is
# removed, so later rows start from the defaults.
# One example per section of the gallery: SECTION TYPE PROPERTY TOKEN.
gallery_colours=(
  "Surfaces Surface effectiveFill surface.level.base.background"
  "Typography Label color text.display.color"
  "Buttons Button fill button.variant.primary.background"
  "Choices Switch indicator.color toggle.off"
  "Inputs TextField background.color textField.background"
  "Feedback Badge color badge.tone.neutral.background"
  "Lists Divider color divider.color"
)
# The colour ThemeLogic.accept resolves for TOKEN from the package in DIR,
# a directory of the sandbox tree such as themes/vgs, as `#rrggbbaa`.
resolved_token() { # DIR TOKEN
  node -e '
const fs = require("fs"), path = require("path");
const [repo, dir, token] = process.argv.slice(1);
const { load } = require(path.join(repo, "bin", "lib", "qml-library.js"));
const logic = load(path.join(repo, "shell", "Commons", "ThemeLogic.js"));
const { TOKENS } = load(path.join(repo, "shell", "Commons", "Tokens.js"));
const result = logic.accept(TOKENS, fs.readFileSync(path.join(repo, dir, "theme.json"), "utf8"));
if (!result.ok) { process.stderr.write("resolved_token: " + logic.refusalLine(result) + "\n"); process.exit(1); }
let value = result.values;
for (const key of token.split(".")) value = value === undefined ? undefined : value[key];
if (typeof value !== "string") { process.stderr.write("resolved_token: absent token=" + token + "\n"); process.exit(1); }
console.log(value);' "$repo" "$1" "$2"
}
gallery_colour() { ipc smoke galleryColour window vgs.gallery "$@"; }
# A copy of the catalog's flexoki-light package in DIR/NAME, NAME being
# flexoki-light unless given. Another NAME is written into theme.json's
# name field, since the judge refuses a package whose name is not its
# folder's.
plant_flexoki_light() { # DIR [NAME]
  local name="${2:-flexoki-light}" source="$repo/themes/catalog/flexoki-light"
  mkdir -p -- "$1/$name" && cp -- "$source/theme.json" "$source/terminal.json" "$1/$name/" || return
  if [[ $name != flexoki-light ]]; then
    python3 -c '
import json, sys
path, name = sys.argv[1:]
with open(path) as f: data = json.load(f)
if data.get("name") != "flexoki-light": sys.exit("plant_flexoki_light: name=%r path=%s\nthe copied theme.json does not carry the name flexoki-light" % (data.get("name"), path))
data["name"] = name
with open(path, "w") as f: json.dump(data, f, indent=2); f.write("\n")
with open(path) as f:
    if json.load(f).get("name") != name: sys.exit("plant_flexoki_light: rename-failed path=%s\nthe name field was not rewritten to %s" % (path, name))
' "$1/$name/theme.json" "$name"
  fi
}

plant_flexoki_light "$installed" || fail "the flexoki-light copy could not be installed"
revision_before="$(theme_member revision)"
expect "the fixture applies the light package" ok probe theme-apply flexoki-light
expect_poll "the light apply's result reaches the fixture" 4 applies
expect "the light apply wrote the shell's file" "applied applied flexoki-light None" applied
expect_poll "current follows the light apply" '"flexoki-light"' theme_member current
expect_poll "revision rose after the light apply" rose revision_rose
expect "the gallery summons under the light package" ok ipc shell summon window vgs.gallery '{}'
expect_poll "the light gallery maps one window" 1 window_count "VGS Components"
for row in "${gallery_colours[@]}"; do
  read -r section type property token <<<"$row"
  if ! light="$(resolved_token themes/catalog/flexoki-light "$token")" || ! default="$(resolved_token themes/vgs "$token")"; then
    fail "the judge resolves $token for the light and vgs packages"
    continue
  fi
  if [[ $light == "$default" ]]; then fail "the light package's $token differs from vgs: both $light"; else ok "the light package's $token differs from vgs"; fi
  expect_poll "the gallery's $section example draws the light package's $token" "$light" gallery_colour "$section" "$type" "$property"
done
expect "hiding the light gallery is allowed" ok ipc shell hide window vgs.gallery
expect_poll "the light gallery's window is gone" 0 window_count "VGS Components"

revision_before="$(theme_member revision)"
expect "the fixture applies vgs after the light package" ok probe theme-apply vgs
expect_poll "the vgs apply after the light package reaches the fixture" 5 applies
expect "the vgs apply after the light package wrote the shell's file" "applied applied vgs None" applied
expect_poll "current follows the vgs apply after the light package" '"vgs"' theme_member current
expect_poll "revision rose after the vgs apply after the light package" rose revision_rose
rm -rf -- "${installed:?}/flexoki-light"

# Every scan ends with a follow, which applies the applied package again
# once it changed under an unedited theme file. The installed smoke
# package's accent changes, a rescan re-applies it, and the package's own
# bytes come back with vgs applied after it. The core loads once per
# sandbox, so no ThemeRunner copy without the follow can stand in as a
# control; a shell that never follows fails the accent row.
expect "the fixture applies smoke for the follow rows" ok probe theme-apply smoke
expect "the smoke apply for the follow rows ends" idle theme_idle
cp -- "$installed/smoke/theme.json" "$sandbox/smoke-theme.json"
printf '%s\n' '{ "schemaVersion": 1, "name": "smoke", "tokens": { "palette": { "accent": "#12ab37" } } }' >"$installed/smoke/theme.json"
theme_follow_started_ns="$(python3 -c 'import time; print(time.monotonic_ns())')"
rescan "a rescan for the follow is accepted"
expect_poll "the follow re-applies the changed package" '"#ff12ab37"' ipc smoke themeValue palette.accent
expect "the follow ends" idle theme_idle
python3 -c 'import sys,time; print("theme-follow: rescan-to-idle-ms=" + str((time.monotonic_ns() - int(sys.argv[1])) // 1000000))' "$theme_follow_started_ns"
expect "last holds the follow's re-apply" '"reapplied"' last_part result.follow
cp -- "$sandbox/smoke-theme.json" "$installed/smoke/theme.json"
expect "the fixture applies vgs after the follow rows" ok probe theme-apply vgs
expect "the vgs apply after the follow rows ends" idle theme_idle

expect "disabling the fixture after the theme rows is allowed" ok ipc shell setPluginEnabled acme.probe false
restore_theme_core_config
expect_poll "the browser service restores before its panel rows" false ipc smoke readInstance service vgs.themes setupPending
theme_core_restore=false

# ---- vgs.themes: the themes panel ----------------------------------------
# The first-party themes plugin: its shortcut opens an unanchored panel,
# and a click on a row applies that package. The panel is read back
# through what it draws: each
# ThemeRow's visible texts (name, source, badges, then one line per
# problem of the last result) and its swatch colours. An installed copy of
# dawn, a renamed copy of the catalog's flexoki-light under a name no
# catalog lists, shadows a copy the block plants among the sandbox tree's
# shipped packages, beside the installed `smoke` and the
# refused `mismatch` the rows above left. A fixture target that fails gives
# the result a failed target, one that runs code a file the apply dropped
# from `smoke`, and a stand-in runner a target state the panel names
# nowhere. The block leaves vgs applied for the wallpaper block after it,
# which disables the plugin.
theme_rows() { ipc smoke itemTexts panel vgs.themes ThemeRow | py_reply 'import json,sys; print(json.dumps(sorted(json.load(sys.stdin))))'; }
# The rows whose name is NAME, in tree order.
theme_row() { ipc smoke itemTexts panel vgs.themes ThemeRow | py_reply 'import json,sys; print(json.dumps([r for r in json.load(sys.stdin) if r[0]==sys.argv[1]]))' "$1"; }
# The swatch of the one row named NAME whose secondary line is SECONDARY:
# its chip count and whether a chip draws COLOUR, as `#rrggbbaa`.
theme_swatch() {
  local texts colours
  texts="$(ipc smoke itemTexts panel vgs.themes ThemeRow)" && colours="$(ipc smoke itemColours panel vgs.themes ThemeSwatch QQuickRectangle)" || return
  python3 -c 'import json,sys; t,c=json.loads(sys.argv[1]),json.loads(sys.argv[2]); m=[c[i] for i,r in enumerate(t) if r[:2]==sys.argv[3:5]]; print(json.dumps([len(m[0]), sys.argv[5] in m[0]]) if len(m)==1 else "rows=%d" % len(m))' "$texts" "$colours" "$1" "$2" "$3"
}
# The unanchored layer starts below the reserved bar. Qt reports an
# item's box inside that layer; add the compositor's layer position.
themes_item_box() {
  local rect layer
  rect="$(ipc smoke windowGeometry panel vgs.themes "$1" "$2")" || return 1
  if [[ $rect == absent ]]; then echo absent; return; fi
  layer="$(surface_box vgs:panel)" || return 1
  python3 -c 'import json,sys; l=json.loads(sys.argv[1]); r=json.loads(sys.argv[2]); print(json.dumps([l[0] + r[0], l[1] + r[1], r[2], r[3]]))' "$layer" "$rect"
}
# Keep point_item's moving-box and hover checks with the layer's position.
# The lookup override stays inside this click and cannot affect later rows;
# the subshell that holds it raises smoke_poll_scope, so the click keeps
# the harness bound. A failed click prints the item's box, whether it
# reports the pointer and where the compositor has the pointer.
themes_click_item() {
  (
    smoke_poll_scope=$((smoke_poll_scope + 1))
    control_box() { themes_item_box "$3" "$4"; }
    click_item panel vgs.themes "$@" && exit 0
    printf 'themes-click: refused item=[%s] box=%s hovered=%s pointer=[%s]\n' "$*" \
      "$(themes_item_box "$1" "$2")" "$(control_hovered panel vgs.themes "$1" "$2")" "$(hypr cursorpos)" >&2
    exit 1
  )
}
# Both Probe readers look up the same visible, enabled item. For a
# NavigationRow, revealText also scrolls it into view on that reading.
# A running apply disables the rows and a running catalog action the buttons.
themes_item_shown() { [[ $1 != absent ]] && echo shown || echo absent; }
# themes_item_ready TYPE TEXT: 0 once themes_item_shown reads shown,
# polled every 0.2 s for smoke_poll_bound_ms; a list item is revealed in
# its view at each reading. 1 when it never shows, with no click.
themes_item_ready() {
  local _ reading reader=itemGeometry
  [[ $1 != NavigationRow ]] || reader=revealText
  smoke_poll_tries 200
  for _ in $(seq 1 "$smoke_poll_n"); do
    reading="$(ipc smoke "$reader" panel vgs.themes "$1" "$2")" || return
    [[ $(themes_item_shown "$reading") == shown ]] && return 0
    sleep 0.2
  done
  printf 'themes-click: refused item=[%s %s] shown=absent\n' "$1" "$2" >&2
  return 1
}
# click_row NAME: one click_item on the enabled list item NAME once it
# shows.
click_row() {
  themes_item_ready NavigationRow "$1" || return 1
  themes_click_item NavigationRow "$1"
}
# Whether the panel draws a label reading TEXT: True or False.
panel_label() { ipc smoke itemTexts panel vgs.themes DisplayedText | py_reply 'import json,sys; print([sys.argv[1]] in json.load(sys.stdin))' "$1"; }
panel_open() { [[ $(ipc smoke readInstance panel vgs.themes packages) != absent ]] && echo open || echo closed; }
scroll_themes() { ipc smoke scrollTo panel vgs.themes "$1" >/dev/null; }
# click_button TEXT [TYPE]: one click_item on the enabled control of TYPE,
# Button unless given, reading TEXT, once it shows.
click_button() {
  local type="${2:-Button}"
  themes_item_ready "$type" "$1" || return 1
  themes_click_item "$type" "$1"
}
# A click the panel does not cover: the lower-left quarter of the screen,
# away from the right section the panel opens under.
click_outside() { click "$((mon_w / 4))" "$((mon_h * 3 / 4))"; }

expect "the themes panel is enabled as first-party" True plugin_enabled vgs.themes
expect "the unanchored themes panel summons" ok ipc shell summon panel vgs.themes '{}'
expect_poll "the unanchored themes panel maps one panel surface" 1 layer_count vgs:panel
expect "hiding the unanchored themes panel is allowed" ok ipc shell hide panel vgs.themes
expect_poll "the unanchored themes panel's surface is gone" 0 layer_count vgs:panel
# A user file can retain the former bar entry. The bar skips it while the
# panel and service stay enabled, and a configuration reload preserves it.
cp -p -- "$home/.config/vgshell/shell.json" "$sandbox/themes-bar-shell.json"
python3 - "$home/.config/vgshell/shell.json" <<'PYENTRY'
import json, os, sys
path = sys.argv[1]
with open(path) as source: doc = json.load(source)
layout = doc["bar"]["layout"]
assert all(entry["id"] != "vgs.themes" for entries in layout.values() for entry in entries)
layout["right"].append({"id": "vgs.themes"})
with open(path + ".next", "w") as output: json.dump(doc, output)
os.replace(path + ".next", path)
PYENTRY
cp -p -- "$home/.config/vgshell/shell.json" "$sandbox/themes-bar-entry.json"
former_themes_entry() { ipc shell listShellConfig | py_reply 'import json,sys; print(any(e["id"] == "vgs.themes" for entries in json.load(sys.stdin)["bar"]["layout"].values() for e in entries))'; }
former_entry_preserved() { cmp -s -- "$sandbox/themes-bar-entry.json" "$home/.config/vgshell/shell.json" && echo same || echo differs; }
widget_absent() { bar_widget_ids | py_reply 'import json,sys; rows=json.load(sys.stdin); print(bool(rows) and all(sys.argv[1] not in ids for ids in rows))' "$1"; }
expect "the shell reads the former themes bar entry" ok ipc shell reloadConfig
expect_poll "the effective configuration retains the former themes bar entry" True former_themes_entry
expect_poll "every bar holds no themes widget with its former entry present" True widget_absent vgs.themes
widget_absence_control() { (failures=0 behaviour_failures=0; expect "the mounted fixture is absent" True widget_absent acme.tick >"$sandbox/themes-widget-absence-control.log"; echo "$failures"); }
expect "control: the no-widget assertion rejects a mounted fixture" 1 widget_absence_control
expect "the themes service stays built with its former bar entry" True record_exists vgs.themes
expect "reloading preserves the user's former themes bar entry" same former_entry_preserved
cp -p -- "$sandbox/themes-bar-shell.json" "$home/.config/vgshell/shell.json.next"
mv -T -- "$home/.config/vgshell/shell.json.next" "$home/.config/vgshell/shell.json"
expect "the shell reads the restored bar entries" ok ipc shell reloadConfig
expect_poll "the former themes bar entry is removed from the fixture configuration" False former_themes_entry
themes_panel_bind() { hypr -j binds | py_reply 'import json,sys; print(json.dumps([[b["modmask"], b["key"]] for b in json.load(sys.stdin) if b["description"] == "vgs.themes:panel" and b.get("submap", "") in ("", "default")]))'; }
expect_poll "the nested instance binds SUPER+CTRL+J to the themes panel" '[[68, "J"]]' themes_panel_bind
# Every vgs.themes instance a rescan rebuilds with the panel closed: the
# background on every screen, and the service.
themes_instances=$((monitors + 1))

terminal_stand_in
expect_poll "the themes TUI probe is not running" false lent tui.probing
if [[ "$(lent tui.launcher)" == '"missing"' ]]; then
  expect "a setup theme-add open answers launcher-missing" "refused: tui=core/theme-add reason=launcher-missing" ipc shell openTui core/theme-add
fi
expect_poll "the themes TUI launcher is present" '"present"' lent tui.launcher


# Browser theme's Turn on, D061: the service publishes what `vgshell theme
# setup` says of the Chromium-family writer. The sandbox tree ships no
# target, so the row reads not shipped until the row copies the chromium
# target in and the service starts again. qml-smoke.sh hides the host's
# writer from every sandbox shell, and chromium resolves to the device
# fakes' stand-in (scripts/smoke/devices.sh), so on any host the Settings page
# then offers Turn on, whose button opens the plugin's
# browser-policy TUI. The stand-in terminal runs no plugin script
# (scripts/test-themes-browser-policy-tui.sh runs this one), and the
# sandbox tree's bin/vgshell-browser-policy stays the harness's sentinel. The
# row holds the run live, reads the argv the press handed the terminal,
# then puts a stand-in writer on the shell's PATH itself, the state the
# run's end reads, and releases the run. The run's end then reads
# Installed and withdraws the button. The control: the manager refuses the
# act while the tree ships no target and once the writer is there. Then
# Settings itself: each open asks for a scan, so a writer that arrives
# with no scan of the row's own reads installed once the window opens
# again, and a Settings copy whose open() asks for none leaves the row
# offering the install. The target leaves the tree before any apply.
browser_theming() { status_row vgs.themes browserTheming | py_reply 'import json,sys; r=json.load(sys.stdin); print(json.dumps([r["report"], r["tone"], r["action"]["offered"]]))'; }
browser_text() { status_row vgs.themes browserTheming | py_reply 'import json,sys; r=json.load(sys.stdin); print(json.dumps(r["value"]["text"] if r["value"] else None))'; }
themes_source_dir() { ipc shell listPlugins | py_reply 'import json,sys; print(next((p["dir"] for p in json.load(sys.stdin)["plugins"] if p["id"] == "vgs.themes"), "absent"))'; }
themes_bundled_dir="$repo/shell/plugins/vgs.themes"
themes_control_dir="$home/.config/vgshell/plugins/vgs.themes"
expected_errors+=('settings: vgs\.themes/browserTheming refused: action=browserTheming reason=not-offered')
settings_page_open vgs.themes
browser_theming_location() { ipc smoke setupRows window vgs.settings | py_reply 'import json,sys; print(json.dumps([[row["key"], row["kind"], row["chips"], row["buttons"]] for row in json.load(sys.stdin) if row["key"]=="browserTheming"]))'; }
expect_poll "browser theming with no target shipped is an extra with no tag and nothing to press" '[["browserTheming", "", [], []]]' browser_theming_location
expect_poll "a tree that ships no target reads browser theming not shipped" '"This version of VGS cannot put themes in your browser"' browser_text
expect "the manager refuses the install while no target ships" "refused: action=browserTheming reason=not-offered" settings_act vgs.themes browserTheming
expect "chromium resolves to the device stand-in on the shell's PATH" "$shim/chromium" shell_resolves chromium
expect "the browser-policy writer is absent from the shell's PATH" none shell_resolves vgshell-browser-policy
mkdir -- "$repo/themes/targets/chromium"
theme_browser_target="$repo/themes/targets/chromium"
cp -R -- "$source_repo/themes/targets/chromium/." "$theme_browser_target"
expect "the themes plugin is disabled to read the shipped target" ok ipc shell setPluginEnabled vgs.themes false
expect_poll "the themes service is gone" False record_exists vgs.themes
expect "the themes plugin is enabled again with the target shipped" ok ipc shell setPluginEnabled vgs.themes true
expect_poll "the themes service is built again" True record_exists vgs.themes
# Each change of the plugin set queues a scan and a follow, which holds the
# theme lock; the rows below apply only once it ends.
expect "the follow after the themes restart ends" idle theme_idle
expect_poll "the service reads the shipped target's setup" '"Off"' browser_text
first_setup="$(browser_theming)" || first_setup=unreadable
case $first_setup in
  '["reported", "info", true]')
    expect_poll "the browser theming extra offers its enabled install button" '[["browserTheming", "", [], [{"text": "Turn on", "tui": "browser-policy", "tone": "", "enabled": true, "filled": false}]]]' browser_theming_location
    forget_record
    [[ ! -e $sandbox/run-hold && ! -L $sandbox/run-hold ]] || { fail "themes: a terminal run hold is already present"; return 1; }
    hold_runs
    theme_browser_run_held=true
    settings_press --type StepButton "Turn on" || fail "the click on Turn on failed"
    expect_poll "Turn on hands the terminal the browser-policy TUI" "$(words vgs.themes/browser-policy tui/browser-policy.sh)" recorded_tail
    expect_poll "the browser-policy run is live under the hold" busy key_idle vgs.themes/browser-policy
    install_theme_browser_writer
    expect "the writer resolves to the row's stand-in on the shell's PATH" "$shim/vgshell-browser-policy" shell_resolves vgshell-browser-policy
    release_runs
    theme_browser_run_held=false
    expect_run_end "the browser-policy run ends" vgs.themes/browser-policy
    expect_poll "the run's end asks again: the writer reads installed, offering nothing" '["reported", "success", false]' browser_theming
    forget_record
    expect "the manager refuses the install once the writer is there" "refused: action=browserTheming reason=not-offered" settings_act vgs.themes browserTheming
    expect "the refused install started no terminal" absent recorded
    restore_theme_browser_writer
    rescan "a browser theming rescan after the writer goes away is accepted"
    expect_poll "the requirements revision makes browser theming read missing again" '["reported", "info", true]' browser_theming
    expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.themes')
    themes_publish_control themes-no-requirement-refresh
    # The scan has landed when rescan returns; its log line says whether it
    # replaced the plugin set, which the landing does not.
    scans="$(log_lines 'plugins: scan complete changed=true')" || fail "the instance log is unreadable before the mutant themes copy"
    rescan "the mutant themes plugin rescan is accepted"
    expect_log "the mutant themes copy is published" "$((scans + 1))" 'plugins: scan complete changed=true'
    expect_poll "the mutant themes copy is the discovered source" "$themes_control_dir" themes_source_dir
    expect_poll "the mutant themes service reads the missing writer at build" '["reported", "info", true]' browser_theming
    install_theme_browser_writer
    expect "the control writer resolves on the shell's PATH" "$shim/vgshell-browser-policy" shell_resolves vgshell-browser-policy
    scans="$(log_lines 'plugins: scan complete changed=false')" || fail "the instance log is unreadable before the control rescan"
    rescan "the control rescan is accepted"
    expect_log "the control rescan ends without a rebuild" "$((scans + 1))" 'plugins: scan complete changed=false'
    expect "control: without requirements revision the browser row stays stale" '["reported", "info", true]' browser_theming
    themes_release_control
    scans="$(log_lines 'plugins: scan complete changed=true')" || fail "the instance log is unreadable before the bundled themes restore"
    rescan "the real themes plugin rescan is accepted"
    expect_log "the bundled themes plugin is published" "$((scans + 1))" 'plugins: scan complete changed=true'
    expect_poll "the bundled themes plugin is the discovered source again" "$themes_bundled_dir" themes_source_dir
    expect_poll "the real requirements revision reads the installed writer" '["reported", "success", false]' browser_theming
    restore_theme_browser_writer
    scans="$(log_lines 'plugins: scan complete changed=false')" || fail "the instance log is unreadable before the positive requirements rescan"
    rescan "the positive requirements revision rescan is accepted"
    expect_log "the positive requirements revision rescan ends without a rebuild" "$((scans + 1))" 'plugins: scan complete changed=false'
    expect_poll "the bundled themes service reads the missing writer after a rescan" '["reported", "info", true]' browser_theming
    settings_source_dir() { ipc shell listPlugins | py_reply 'import json,sys; print(next((p["dir"] for p in json.load(sys.stdin)["plugins"] if p["id"] == "vgs.settings"), "absent"))'; }
    reopen_settings() { # LABEL
      expect "$1: the Settings window is hidden" ok ipc shell hide window vgs.settings
      expect "$1: Settings is summoned on the themes page again" ok ipc shell summon window vgs.settings '{"plugin":"vgs.themes"}'
      expect_poll "$1: the Settings window shows the themes page" '"vgs.themes"' ipc smoke readInstance window vgs.settings page
    }
    install_theme_browser_writer
    expect "the writer for the reopen resolves on the shell's PATH" "$shim/vgshell-browser-policy" shell_resolves vgshell-browser-policy
    expect "before the reopen the row still offers the install" '["reported", "info", true]' browser_theming
    scans="$(log_lines 'plugins: scan complete')" || fail "the instance log is unreadable before the Settings reopen"
    reopen_settings "the writer's arrival"
    expect_log "reopening Settings starts a scan" "$((scans + 1))" 'plugins: scan complete'
    expect_poll "reopening Settings reads the writer installed, offering nothing" '["reported", "success", false]' browser_theming
    expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.settings')
    bundled_settings="$(settings_source_dir)" || fail "the bundled Settings source is unreadable"
    if ! publish_plugin_control themes-settings-no-reopen-rescan vgs.settings theme_settings_module; then
      fail "the Settings reopen control could not drop the open rescan"
      return 1
    fi
    ok "the Settings reopen control drops the open rescan"
    scans="$(log_lines 'plugins: scan complete changed=true')" || fail "the instance log is unreadable before the mutant Settings copy"
    rescan "the mutant Settings rescan is accepted"
    expect_log "the mutant Settings copy is published" "$((scans + 1))" 'plugins: scan complete changed=true'
    theme_settings_entry="$home/.config/vgshell/plugins/vgs.settings"
    expect "the installed Settings entry points to the owned control" "$theme_settings_module" readlink -- "$theme_settings_entry"
    expect_poll "the mutant Settings copy is the discovered source" "$theme_settings_entry" settings_source_dir
    restore_theme_browser_writer
    scans="$(log_lines 'plugins: scan complete changed=false')" || fail "the instance log is unreadable before the control's missing-writer rescan"
    rescan "the control's missing-writer rescan is accepted"
    expect_log "the control's missing-writer rescan ends" "$((scans + 1))" 'plugins: scan complete changed=false'
    reopen_settings "the control's start"
    expect_poll "the control starts with the install offered" '["reported", "info", true]' browser_theming
    install_theme_browser_writer
    expect "the control writer for the reopen resolves on the shell's PATH" "$shim/vgshell-browser-policy" shell_resolves vgshell-browser-policy
    scans="$(log_lines 'plugins: scan complete')" || fail "the instance log is unreadable before the control reopen"
    reopen_settings "the control"
    # No line marks a scan not asked for, so the control waits the 5 s
    # window expect_log gives the real reopen's scan, then looks.
    for _ in $(seq 1 25); do
      now="$(log_lines 'plugins: scan complete')" || { fail "the instance log is unreadable after the control reopen"; break; }
      [[ $now == "$scans" ]] || break
      sleep 0.2
    done
    expect "control: the copy's reopen starts no scan" "$scans" log_lines 'plugins: scan complete'
    expect "control: without the open rescan the row still offers the install" '["reported", "info", true]' browser_theming
    restore_theme_settings_copy
    scans="$(log_lines 'plugins: scan complete changed=true')" || fail "the instance log is unreadable before the bundled Settings restore"
    rescan "the bundled Settings rescan is accepted"
    expect_log "the bundled Settings plugin is published" "$((scans + 1))" 'plugins: scan complete changed=true'
    expect_poll "the bundled Settings is the discovered source again" "$bundled_settings" settings_source_dir
    restore_theme_browser_writer
    scans="$(log_lines 'plugins: scan complete changed=false')" || fail "the instance log is unreadable before the last missing-writer rescan"
    rescan "the last missing-writer rescan is accepted"
    expect_log "the last missing-writer rescan ends" "$((scans + 1))" 'plugins: scan complete changed=false'
    reopen_settings "the bundled Settings"
    expect_poll "the bundled Settings reads the missing writer" '["reported", "info", true]' browser_theming
    ;;
  *)
    fail "the browser theming row reads $first_setup, so Turn on was not pressed"
    ;;
esac
restore_theme_browser_target
settings_page_close vgs.themes

# ---- vgs.themes panel keyboard-only path ----------------------------------
expect "the themes panel opens from its global shortcut" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
expect_poll "the shortcut opens the themes panel" open panel_open
expect_poll "the panel list takes the keyboard" true ipc smoke activeFocusIn panel vgs.themes
expect_poll "the panel starts on the displayed row" '"installed:shipped/vgs"' ipc smoke readInstance panel vgs.themes currentKey
type_keys -k Up || fail "sending Up in the themes panel failed"
expect_poll "Up moves the theme panel cursor to smoke" '"installed:installed/smoke"' ipc smoke readInstance panel vgs.themes currentKey
expect_poll "the displayed badge stays on vgs while the cursor moves" '[["vgs", "shipped", "In use"]]' theme_row vgs
type_keys -k Space || fail "sending Space on the selected theme row failed"
expect_poll "Space applies the selected theme row" '"smoke"' lent theme.last.result.theme
expect_poll "the shell displays the keyboard-applied theme" smoke ipc smoke themeName
type_keys -k Escape || fail "closing the themes panel from the keyboard failed"
expect_poll "Escape closes the keyboard-opened themes panel" closed panel_open
expect "the keyboard-applied theme ends" idle theme_idle
expect "the fixture applies vgs after the panel keyboard path" "ok theme=vgs state=applied shell=applied" "${shell_env[@]}" "$repo/bin/vgshell" theme apply vgs
expect "the vgs apply after the panel keyboard path ends" idle theme_idle

catalog_installed="$sandbox/catalog-smoke-installed"
catalog_wallpapers="$sandbox/catalog-smoke-wallpapers"
catalog_wallpapers_gate="$sandbox/catalog-smoke-wallpapers-gate"
catalog_row_installed="$sandbox/catalog-row-smoke-installed"
catalog_installed_state() { [[ -e $catalog_installed ]] && echo installed || echo absent; }
catalog_wallpapers_state() { [[ -e $catalog_wallpapers ]] && echo installed || echo absent; }
catalog_row_installed_state() { [[ -e $catalog_row_installed ]] && echo installed || echo absent; }
wait_catalog_installed() { local _; for _ in $(seq 1 100); do [[ $(catalog_installed_state) == installed ]] && { echo installed; return; }; sleep 0.2; done; catalog_installed_state; }
wait_catalog_wallpapers() { local _; for _ in $(seq 1 100); do [[ $(catalog_wallpapers_state) == installed ]] && { echo installed; return; }; sleep 0.2; done; catalog_wallpapers_state; }
wait_catalog_row_installed() { local _; for _ in $(seq 1 100); do [[ $(catalog_row_installed_state) == installed ]] && { echo installed; return; }; sleep 0.2; done; catalog_row_installed_state; }
stand_in_vgshell "
case \${2:-} in
  catalog)
    installed=false; imagery=false
    row_installed=false
    [[ -e $(printf %q "$catalog_installed") ]] && installed=true
    [[ -e $(printf %q "$catalog_wallpapers") ]] && imagery=true
    [[ -e $(printf %q "$catalog_row_installed") ]] && row_installed=true
    printf '{\"entries\":[{\"name\":\"catalog-row-smoke\",\"mode\":\"light\",\"palette\":{\"background\":\"#ffffffff\",\"foreground\":\"#111111ff\",\"accent\":\"#aa55ffff\",\"success\":\"#22aa22ff\",\"warning\":\"#ddaa00ff\",\"danger\":\"#cc2222ff\",\"info\":\"#3399ccff\"},\"imagery\":null,\"installed\":%s,\"imageryInstalled\":false,\"imageryUpdate\":false,\"definitionUpdate\":false},{\"name\":\"catalog-smoke\",\"mode\":\"dark\",\"palette\":{\"background\":\"#101010ff\",\"foreground\":\"#eeeeeeff\",\"accent\":\"#3366ffff\",\"success\":\"#22aa22ff\",\"warning\":\"#ddaa00ff\",\"danger\":\"#cc2222ff\",\"info\":\"#3399ccff\"},\"imagery\":{\"repo\":\"https://example.invalid/themes\",\"release\":\"themes\",\"archive\":\"catalog-smoke.tar.gz\",\"size\":12582912,\"sha256\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\"},\"installed\":%s,\"imageryInstalled\":%s,\"imageryUpdate\":false,\"definitionUpdate\":false}]}\n' \"\$row_installed\" \"\$installed\" \"\$imagery\"
    exit 0
    ;;
  install)
    if [[ \${4:-} == catalog-smoke ]]; then
      touch -- $(printf %q "$catalog_installed")
      printf '{\"state\":\"ok\",\"theme\":\"catalog-smoke\",\"path\":\"%s\",\"shadows\":null,\"reason\":null}\n' $(printf %q "$installed/catalog-smoke")
      exit 0
    fi
    if [[ \${4:-} == catalog-row-smoke ]]; then
      touch -- $(printf %q "$catalog_row_installed")
      printf '{\"state\":\"ok\",\"theme\":\"catalog-row-smoke\",\"path\":\"%s\",\"shadows\":null,\"reason\":null}\n' $(printf %q "$installed/catalog-row-smoke")
      exit 0
    fi
    ;;
  apply)
    if [[ \${4:-} == catalog-row-smoke ]]; then
      printf '{\"state\":\"applied\",\"shell\":\"applied\",\"targets\":[],\"theme\":\"catalog-row-smoke\",\"reason\":null}\n'
      exit 0
    fi
    ;;
  wallpapers)
    if [[ \${4:-} == catalog-smoke ]]; then
      printf '{\"state\":\"downloading\",\"bytes\":3000000,\"total\":12582912}\n'
      for _ in \$(seq 1 100); do [[ -e $(printf %q "$catalog_wallpapers_gate") ]] && break; sleep 0.2; done
      touch -- $(printf %q "$catalog_wallpapers")
      printf '{\"state\":\"ok\",\"theme\":\"catalog-smoke\",\"wallpapers\":\"installed\",\"images\":1,\"sha256\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"reason\":null}\n'
      exit 0
    fi
    ;;
esac"
plant_flexoki_light "$repo/themes" dawn || fail "the shipped dawn copy could not be planted"
plant_flexoki_light "$installed" dawn || fail "the installed dawn copy could not be planted"
expect "the shortcut opens the themes panel" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
expect_poll "the shortcut opens the themes panel for its content checks" open panel_open
expect_poll "the panel lists every package with its source and badges" '[["catalog-row-smoke", "light, no wallpapers", "Install"], ["catalog-smoke", "dark, wallpapers 13 MB", "Install"], ["dawn", "installed"], ["dawn", "shipped", "Another theme with this name is used"], ["mismatch", "installed, This theme is damaged: its name and its folder do not match. Choose another theme.", "Unavailable"], ["smoke", "installed"], ["vgs", "shipped", "In use"]]' theme_rows
expect "an accepted package's row draws its palette" '[7, true]' theme_swatch smoke installed '#12ab34ff'
expect "a refused package's row draws no swatch" '[0, false]' theme_swatch mismatch "installed, This theme is damaged: its name and its folder do not match. Choose another theme." '#12ab34ff'
expect "a shadowed package's row draws no swatch" '[0, false]' theme_swatch dawn shipped '#12ab34ff'
expect_poll "the panel lists a catalog row with its mode, wallpaper size and install action" '[["catalog-smoke", "dark, wallpapers 13 MB", "Install"]]' theme_row catalog-smoke
expect "the catalog row draws its palette" '[7, true]' theme_swatch catalog-smoke "dark, wallpapers 13 MB" '#3366ffff'
expect_poll "an uninstalled catalog row can install from a row click" '[["catalog-row-smoke", "light, no wallpapers", "Install"]]' theme_row catalog-row-smoke
scroll_themes 10000
click_row catalog-row-smoke || fail "the click on the uninstalled catalog row failed"
expect "the uninstalled catalog row click reaches install" installed wait_catalog_row_installed
expect_poll "the installed catalog row loses its install action" '[["catalog-row-smoke", "light, no wallpapers", "Installed"]]' theme_row catalog-row-smoke
click_row catalog-row-smoke || fail "the click on the installed catalog row failed"
expect_poll "the installed catalog row click applies that package" '"catalog-row-smoke"' lent theme.last.result.theme

# Close the panel, change its source, and open the panel the rescan built.
panel_source() { # LABEL EXPECTED_DIRECTORY ACTION [ARG...]
  local label="$1" expected_dir="$2" before
  shift 2
  click_outside || { fail "$label: the click closing the themes panel failed"; return 1; }
  expect_poll "the themes panel closes before $label" closed panel_open
  "$@" || { fail "$label: the source could not be changed"; return 1; }
  before="$(builds)" || { fail "$label: buildCount unreadable"; return 1; }
  rescan "a rescan builds $label"
  expect_poll "$label rebuilds every vgs.themes instance" "$((before + themes_instances))" builds
  expect_poll "$label discovers the selected plugin source" "$expected_dir" themes_source_dir
  expect "the follow the rescan for $label queued ends" idle theme_idle
  expect "$label: the shortcut opens the themes panel" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
  expect_poll "$label opens" open panel_open
}
step() {
  local message="$1"
  shift
  "$@" || { fail "$message"; return 1; }
}
panel_source "the catalog install control" "$themes_control_dir" themes_publish_control themes-no-catalog-install || return 1
expect "the catalog install control invokes the install path" ok ipc smoke invokeInstance panel vgs.themes installCatalog catalog-smoke
expect "the catalog install control leaves the catalog uninstalled" absent catalog_installed_state
panel_source "the restored catalog install action" "$themes_bundled_dir" themes_release_control || return 1
expect_poll "the restored catalog install action lists the row" '[["catalog-smoke", "dark, wallpapers 13 MB", "Install"]]' theme_row catalog-smoke

scroll_themes 10000
click_button "Install" RowAction || fail "the click on the catalog Install button failed"
expect "the catalog Install button reaches the theme capability" installed wait_catalog_installed
expect_poll "the panel is open after catalog install" open panel_open
# The action is inside its item: pointing at it puts the list's plate on
# that theme without moving the keyboard selection.
expect_poll "the catalog install changes the row to an installed catalog theme without wallpapers" '[["catalog-smoke", "dark, wallpapers 13 MB", "Installed", "Download wallpapers"]]' theme_row catalog-smoke


scroll_themes 10000
click_button "Download wallpapers" RowAction || fail "the click on the catalog Download wallpapers button failed"
expect_poll "the clicked catalog wallpaper download shows the browser progress text" '[["catalog-smoke", "dark, wallpapers 13 MB", "Installed", "Downloading 3 of 13 MB", "Download wallpapers"]]' theme_row catalog-smoke
touch -- "$catalog_wallpapers_gate"
expect "the clicked catalog Download wallpapers button reaches the theme capability" installed wait_catalog_wallpapers
expect_poll "the clicked catalog wallpaper download removes the download action" '[["catalog-smoke", "dark, wallpapers 13 MB", "Installed"]]' theme_row catalog-smoke
rm -f -- "$catalog_wallpapers" "$catalog_wallpapers_gate"
# This stand-in stores imagery outside the watched package directory.
# Notify the service when its synthetic filesystem state changes.
expect "the synthetic wallpaper removal refreshes the retained catalog" '' ipc smoke invokeInstance service vgs.themes refreshData ''
click_outside || fail "the click closing the themes panel after clicked wallpaper download failed"
expect_poll "the themes panel closes after clicked wallpaper download" closed panel_open
expect "the shortcut opens the themes panel" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
expect_poll "the themes panel reopens after removing the clicked wallpaper fixture" open panel_open
expect_poll "the catalog wallpaper row offers Download wallpapers again" '[["catalog-smoke", "dark, wallpapers 13 MB", "Installed", "Download wallpapers"]]' theme_row catalog-smoke
scroll_themes 10000
type_keys "catalog-smoke" || fail "typing to the catalog wallpaper row failed"
expect_poll "type-ahead selects the catalog wallpaper row" '"catalog:catalog-smoke"' ipc smoke readInstance panel vgs.themes currentKey
type_keys -M alt -k d -m alt || fail "sending Alt+D on the catalog wallpaper row failed"
expect_poll "the catalog wallpaper download shows the browser progress text" '[["catalog-smoke", "dark, wallpapers 13 MB", "Installed", "Downloading 3 of 13 MB", "Download wallpapers"]]' theme_row catalog-smoke
click_outside || fail "the click closing the themes panel during wallpaper download failed"
expect_poll "the themes panel closes during wallpaper download" closed panel_open
expect "the shortcut opens the themes panel" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
expect_poll "the themes panel reopens during wallpaper download" open panel_open
expect_poll "the reopened panel reads the wallpaper download progress" '[["catalog-smoke", "dark, wallpapers 13 MB", "Installed", "Downloading 3 of 13 MB", "Download wallpapers"]]' theme_row catalog-smoke
touch -- "$catalog_wallpapers_gate"
expect "the catalog Download wallpapers button reaches the theme capability" installed wait_catalog_wallpapers
expect_poll "the panel is open after catalog wallpaper download" open panel_open
expect_poll "the catalog wallpaper download removes the download action" '[["catalog-smoke", "dark, wallpapers 13 MB", "Installed"]]' theme_row catalog-smoke
scroll_themes 0
forget_record
click_button "Add from a web address" || fail "the click on Add from a web address failed"
expect_poll "Add from a web address opens the core theme add TUI" \
  "$(core_words core/theme-add "Add a theme" org.vgs.tui theme add)" recorded
expect_run_end "the theme add core run ends before later rows" core/theme-add
restore_vgshell

fixture_target smoke-fails 'accent=@{palette.nope}'
click_row smoke || fail "the click on the smoke row failed"
expect_poll "a click on a row applies its package" '"smoke"' lent theme.last.result.theme
expect_poll "the shell displays the package the row applied" smoke ipc smoke themeName
expect_poll "the applied row is displayed and shows its failed target" '[["smoke", "installed", "In use", "smoke-fails: VGS could not fill the app template. Check for a VGS update."]]' theme_row smoke
# The panel's layout, one finding per broken rule, `[]` the pass: the
# title, each section heading and each row's box start on one content
# edge, as far in from the panel's left side as a row's box ends from its
# right (`edge`); the smoke row's failure line starts at the row's text
# column, where its name is drawn (`column`); and Add from a web address lies inside
# the panel, below the scrolling body (`footer`). Each holds within one
# pixel and reads containment, so a theme with a larger font still
# passes. panel_geometry reads the panel and keeps the reading;
# panel_planted RULE judges that kept reading with one box moved, so each
# rule's control requires its own finding on the reading the rule passed
# and reads the panel no second time. One reading of the panel is paged,
# and takes seconds once the panel lists the whole catalog.
panel_kept="$sandbox/themes-panel-reading"
panel_geometry() {
  local width offset reading
  width="$(ipc smoke themeValue focusRing.width)" && offset="$(ipc smoke themeValue focusRing.offset)" || return
  reading="$(ipc smoke descendantGeometry panel vgs.themes)" || return
  printf '%s %s\n%s\n' "$width" "$offset" "$reading" >"$panel_kept.tmp" && mv -T -- "$panel_kept.tmp" "$panel_kept" || return
  panel_judge "$width" "$offset" "" <<<"$reading"
}
panel_judge() { # RING_WIDTH RING_OFFSET PLANT, the reading on stdin
  py_reply '
import json, sys
rows, ring, plant = json.load(sys.stdin), float(sys.argv[1]) + float(sys.argv[2]), sys.argv[3]
out = []
def shown(r): return r["box"][2] > 0 and r["box"][3] > 0
def inside(j, i):
    while j != -1:
        if j == i: return True
        j = rows[j]["parent"]
    return False
panel = rows[0]["box"]
title = [r["box"][:] for r in rows if r["displayedOwner"] and r.get("role") == "h3" and r["words"] == "Themes" and shown(r)]
heads = [r["box"][:] for r in rows if r["type"] == "SectionHeader" and shown(r)]
items = [i for i, r in enumerate(rows) if r["type"] == "NavigationRow" and shown(r)]
smoke = [i for i in items if rows[i].get("text") == "smoke"]
scroll = [r["box"] for r in rows if r["type"] == "ScrollArea" and shown(r)]
add = [r["box"][:] for r in rows if r["type"] == "Button" and r.get("text") == "Add from a web address" and shown(r)]
if len(title) != 1 or len(heads) != 3 or len(smoke) != 1 or len(scroll) != 1 or len(add) != 1:
    print(json.dumps(["rows title=%d heads=%d smoke=%d scroll=%d add=%d" % (len(title), len(heads), len(smoke), len(scroll), len(add))])); sys.exit()
title, row = title[0], rows[smoke[0]]["box"][:]
name = [rows[j]["box"][:] for j in range(len(rows)) if rows[j]["displayedOwner"] and rows[j]["words"] == "smoke" and inside(j, smoke[0])]
line = [r["box"][:] for r in rows if r["displayedOwner"] and r["words"] == "smoke-fails: VGS could not fill the app template. Check for a VGS update." and shown(r)]
if plant == "edge": row[2] -= 8
if plant == "column" and line: line[0][0] += 8
if plant == "footer": add[0][1] -= 40
edge = title[0]
for b in heads + [row]:
    if abs(b[0] - edge) > 1: out.append("edge x=%.2f title=%.2f" % (b[0], edge))
if abs((edge - panel[0]) - (panel[0] + panel[2] - row[0] - row[2])) > 1: out.append("edge left=%.2f right=%.2f" % (edge - panel[0], panel[0] + panel[2] - row[0] - row[2]))
if len(name) != 1 or len(line) != 1: out.append("column name=%d line=%d" % (len(name), len(line)))
elif abs(line[0][0] - name[0][0]) > 1: out.append("column line=%.2f name=%.2f" % (line[0][0], name[0][0]))
b, s = add[0], scroll[0]
if b[0] < panel[0] - 1 or b[0] + b[2] > panel[0] + panel[2] + 1 or b[1] + b[3] > panel[1] + panel[3] + 1: out.append("footer box=%s panel=%s" % (b, panel))
if b[1] < s[1] + s[3] - ring - 1: out.append("footer top=%.2f body.bottom=%.2f" % (b[1], s[1] + s[3] - ring))
print(json.dumps(out))' "$1" "$2" "$3"
}
panel_planted() { # RULE
  local width offset
  { read -r width offset && panel_judge "$width" "$offset" "$1"; } <"$panel_kept" \
    | py_reply 'import json,sys; print(any(e.startswith(sys.argv[1] + " ") for e in json.load(sys.stdin)))' "$1"
}
geometry expect_poll "the themes panel keeps one content edge, the text column and its footer" '[]' panel_geometry
for rule in edge column footer; do
  expect "control: the themes panel's $rule rule refuses its planted box" True panel_planted "$rule"
done
expect "the previously displayed row loses its badge" '[["vgs", "shipped"]]' theme_row vgs
rm -r -- "$fixture_targets/smoke-fails"
click_row smoke || fail "the second click on the smoke row failed"
expect "the second smoke apply ends" idle theme_idle
expect_poll "a later apply of that package that succeeds clears its failed target" '[["smoke", "installed", "In use"]]' theme_row smoke

# A control that moves after point_item first read its box, as a catalog
# row does when the panel's list grows under a scroll position set before
# it. planted_click MODE TEXT runs click_item on the list item TEXT with
# the list at its top; its first pointer move first scrolls the list down
# by twice the vgs item's height and writes the item's box before and
# after the scroll to $click_plant. With MODE `real`, click_item follows
# the item and clicks it, its subshell standing for the row's own shell
# (smoke_poll_scope). With MODE `single-read`, click_item runs on a
# copy of point_item that reads the box once, the form that clicked before
# the list settled: it hovers where the item was, never finds it under the
# pointer and clicks nothing. The vgs item is the target: the scroll
# leaves it drawn whole, and a click on it applies vgs.
click_plant="$sandbox/click-plant"
# The planted refusals need only a few readings of a deliberately
# unreachable state. Shorten the control bound inside those fixtures.
local themes_pointer_control_bound_ms=400
planted_click() {
  scroll_themes 0 || return 1
  rm -f -- "$click_plant" || return 1
  (
    source "$sandbox/planted-hover.sh" || exit 1
    case "$1" in
      real) smoke_poll_scope=$((smoke_poll_scope + 1)) ;;
      single-read)
        smoke_control_poll_bound_ms=$themes_pointer_control_bound_ms
        source "$sandbox/point-item-single-read.sh" || exit 1 ;;
      *) echo "planted_click: refused: mode=$1" >&2; exit 1 ;;
    esac
    hover() {
      if [[ ! -e $click_plant ]]; then
        local first offset second
        first="$(ipc smoke itemGeometry panel vgs.themes NavigationRow vgs)" \
          && offset="$(python3 -c 'import json,sys; print(int(2 * json.loads(sys.argv[1])[3]) + 1)' "$first")" \
          && scroll_themes "$offset" \
          && second="$(ipc smoke itemGeometry panel vgs.themes NavigationRow vgs)" \
          && printf '%s\n%s\n' "$first" "$second" >"$click_plant.tmp" \
          && mv -T -- "$click_plant.tmp" "$click_plant" || return 1
      fi
      planted_hover "$@"
    }
    themes_click_item NavigationRow "$2"
  )
}
# Whether the plant moved the vgs item by more than its own height: True
# or False, or the plant file's lines when it holds no two boxes.
plant_moved() { python3 -c 'import json,sys; b=[json.loads(l) for l in open(sys.argv[1]).read().splitlines()]; print(abs(b[1][1]-b[0][1]) > b[0][3] if len(b)==2 else b)' "$click_plant"; }
single_read_needle='rect="$(control_box "${lookup[@]}")" || return 1'
point_item_def="$(declare -f point_item)"
point_item_rest="${point_item_def//"$single_read_needle"/}"
if [[ $(( (${#point_item_def} - ${#point_item_rest}) / ${#single_read_needle} )) == 1 ]] \
  && single_read_def="${point_item_def/"$single_read_needle"/"[[ \$i -gt 1 ]] || $single_read_needle"}" \
  && [[ $single_read_def != "$point_item_def" ]] \
  && printf '%s\n' "$single_read_def" >"$sandbox/point-item-single-read.sh" \
  && printf 'planted_%s\n' "$(declare -f hover)" >"$sandbox/planted-hover.sh"; then
  if planted_click single-read vgs; then
    fail "click_item on the single-read point_item clicked for the vgs item the plant moved"
  else
    expect "the plant moved the vgs item under the single-read point_item" True plant_moved
    expect "no apply runs after the single-read point_item" idle theme_idle
    expect "click_item on the single-read point_item clicked nothing" '"smoke"' lent theme.last.result.theme
  fi
  planted_click real vgs || fail "click_item did not click the vgs item the plant moved"
  expect "the plant moved the vgs item under click_item" True plant_moved
  expect_poll "click_item's click on the moved vgs item applies vgs" '"vgs"' lent theme.last.result.theme
  expect "the planted vgs apply ends" idle theme_idle
  scroll_themes 0
  click_row smoke || fail "the click applying smoke after the plant failed"
  expect_poll "smoke is applied again after the plant" '"smoke"' lent theme.last.result.theme
  expect "the smoke apply after the plant ends" idle theme_idle
  expect_poll "the shell displays smoke again after the plant" smoke ipc smoke themeName
else
  fail "the single-read point_item copy could not be written"
fi

# Control: click_item aimed at the vgs row's centre, a stand-in for a
# panel surface the compositor has not yet placed where the probe reads
# it, never finds the smoke row under the pointer, so it clicks nothing.
# The aim is the vgs row's centre as an offset from the smoke row's corner.
if vgs_rect="$(ipc smoke itemGeometry panel vgs.themes NavigationRow vgs)" && [[ $vgs_rect != absent ]] \
  && smoke_rect="$(ipc smoke itemGeometry panel vgs.themes NavigationRow smoke)" && [[ $smoke_rect != absent ]]; then
  read -r vx vy < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); sx,sy=json.loads(sys.argv[2])[:2]; print(int(x+w/2-sx), int(y+h/2-sy))' "$vgs_rect" "$smoke_rect")
  if (
    smoke_control_poll_bound_ms=$themes_pointer_control_bound_ms
    themes_click_item NavigationRow smoke "$vx" "$vy"
  ); then
    fail "click_item clicked for the smoke row at the vgs row's centre"
  else
    ok "click_item clicks nothing at a point the smoke row does not report the pointer over"
  fi
else
  fail "the rows' geometry is unreadable for the click control: vgs=${vgs_rect:-failed} smoke=${smoke_rect:-failed}"
fi

# Controls: a click whose item is ready late, as a row the panel has just
# drawn is on a loaded host. late_click SHELL READER LATE NAME runs
# click_row on the list item NAME in a subshell that replaces READER, a
# function the click reads readiness through, with one answering LATE for
# its first late_reads readings: more than a control's bound reads, fewer
# than the harness bound's. With SHELL `row` the subshell raises
# smoke_poll_scope, as a click's lookup scope does, so the click waits the
# late readings out and clicks. With SHELL `control` it is a control's
# subshell, where smoke_poll_tries gives the polls
# the fixture's short control bound, so the click stops first and clicks
# nothing. Keep the plant through the four 100 ms pointer polls and the
# extra pointer read in themes_click_item's failure diagnostic. That
# also covers the two 200 ms item polls. Each read appends one byte.
late_reads=$((themes_pointer_control_bound_ms / 100 + 1))
late_reads_file="$sandbox/late-reads"
late_click() {
  case $1 in
    row|control) ;;
    *) echo "late_click: refused: shell=$1" >&2; return 1 ;;
  esac
  : >"$late_reads_file" || return 1
  (
    # A row with a missing scope must hit the same bound as the control.
    smoke_control_poll_bound_ms=$themes_pointer_control_bound_ms
    if [[ $1 == row ]]; then
      smoke_poll_scope=$((smoke_poll_scope + 1))
    fi
    eval "late_$(declare -f "$2")" || exit 1
    eval "$2() { printf . >>\"\$late_reads_file\"; if (( \$(stat -c %s -- \"\$late_reads_file\") <= late_reads )); then echo $3; else late_$2 \"\$@\"; fi; }" || exit 1
    click_row "$4"
  )
}
# How the last late_click read its reader: unread with no reading, within
# while every reading was a planted late one, past once it read on.
late_reads_state() {
  local n
  n="$(stat -c %s -- "$late_reads_file")" || return 1
  if ((n == 0)); then echo unread; elif ((n > late_reads)); then echo past; else echo within; fi
}
# One row per reader: the reader, its late answer, the item clicked, the
# package applied before the click, which the control's click leaves
# applied, and what the reader guards. point_item reads control_hovered
# for the pointer report and click_row reads themes_item_shown for the
# enabled row. The table is read on its own file descriptor, so no command
# in the loop reads it.
while read -r reader late item before guard <&3; do
  if late_click control "$reader" "$late" "$item"; then
    fail "a control's click on the $item row clicked through a late $guard"
  else
    expect "a late $guard outlasts a control's click on the $item row" within late_reads_state
    expect "no apply runs after the control's click on the late $item row" idle theme_idle
    expect "the control's click on the late $item row clicks nothing" "\"$before\"" lent theme.last.result.theme
  fi
  late_click row "$reader" "$late" "$item" || fail "the row's click on the $item row stopped before its late $guard"
  expect "the row's click on the $item row reads past its late $guard" past late_reads_state
  expect_poll "the row's click on the late $item row applies $item" "\"$item\"" lent theme.last.result.theme
  expect "the $item apply after the late $guard ends" idle theme_idle
done 3<<'LATE'
control_hovered false vgs smoke pointer report
themes_item_shown absent smoke vgs enabled row
LATE
expect_poll "the shell displays smoke again after the late clicks" smoke ipc smoke themeName

# An installed package's own file for a target that runs code is dropped
# and the template renders in its place: the target is written and the row
# names the file.
fixture_target smoke-drop 'accent=@{palette.accent}' true
mkdir -p -- "$installed/smoke/targets"
printf 'accent=hand\n' >"$installed/smoke/targets/smoke-drop.conf"
click_row smoke || fail "the click applying the smoke row with a dropped file failed"
expect "the dropped-file smoke apply ends" idle theme_idle
expect_poll "the row names the file its apply dropped" '[["smoke", "installed", "In use", "smoke-drop does not use the file smoke-drop.conf of this theme. VGS made one from the colours of the theme."]]' theme_row smoke

# Control: a sandbox copy of the panel that reads no `dropped` names no
# file for the same result, which a panel built after the apply reads from
# `last`; the restored panel names it again. The same copy observes
# catalog writes without changing the catalog or how the panel opens.
themes_probe_catalog_open() { # SOURCE_COPY
  python3 -B - "$1" <<'PYPROBE'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
anchor = "\n    function open(payloadJson) {"
if text.count(anchor) != 1:
    raise SystemExit("themes: expected one ThemesPanel.open() for the catalog probe")
path.write_text(text.replace(anchor, """
    property int repeatedCatalogWrites: 0
    property string previousCatalog: ""
    property string openingCatalog: ""
    property int openingCatalogRevision: -1
    readonly property bool catalogReady: catalogEntries.length > 0
    readonly property bool rereadOpeningCatalog: openingCatalog !== "" && browserData.snapshot !== null
        && browserData.snapshot.revision > openingCatalogRevision
        && JSON.stringify(browserData.snapshot.catalog.entries) === openingCatalog
    onCatalogEntriesChanged: {
        const next = JSON.stringify(catalogEntries);
        if (catalogReady && next === previousCatalog) repeatedCatalogWrites++;
        previousCatalog = next;
    }

    function open(payloadJson) {
        if (catalogReady) {
            openingCatalog = JSON.stringify(catalogEntries);
            openingCatalogRevision = browserData.revision;
        }"""), encoding="utf-8")
PYPROBE
}
panel_qml="$themes_bundled_dir/ThemesPanel.qml"
panel_checkpoint="$sandbox/ThemesPanel.qml.real"
panel_mutant="$sandbox/tree-themes-dropless/shell/plugins/vgs.themes/ThemesPanel.qml"
cp -p -- "$panel_qml" "$panel_checkpoint"
if copy_tree themes-dropless && python3 -B "$repo/scripts/smoke/mutate.py" themes-dropless "$sandbox" &&
    themes_probe_catalog_open "$panel_mutant"; then
  panel_source "the dropless control" "$themes_bundled_dir" publish_theme_source "$panel_qml" "$panel_checkpoint" "$panel_mutant" || return 1
  expect_poll "the dropless control names no dropped file" '[["smoke", "installed", "In use"]]' theme_row smoke
  expect_poll "the service has a catalog to lend at the next open" true ipc smoke readInstance panel vgs.themes catalogReady
  expect "the instrumented panel hides" ok ipc shell hide panel vgs.themes
  expect_poll "the instrumented panel is destroyed" 0 ipc smoke pluginInstances panel vgs.themes
  expect "the shortcut reopens the instrumented panel" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
  expect_poll "the reopened panel receives a newer copy of its retained catalog" true ipc smoke readInstance panel vgs.themes rereadOpeningCatalog
  expect "the reopened panel does not publish unchanged catalog entries" 0 ipc smoke readInstance panel vgs.themes repeatedCatalogWrites
  panel_source "the restored panel" "$themes_bundled_dir" restore_theme_source || return 1
  expect_poll "the restored panel names the dropped file from last" '[["smoke", "installed", "In use", "smoke-drop does not use the file smoke-drop.conf of this theme. VGS made one from the colours of the theme."]]' theme_row smoke
else
  fail "the dropless control could not be prepared"
fi
rm -r -- "$fixture_targets/smoke-drop" "$installed/smoke/targets"
click_row smoke || fail "the click applying the smoke row with nothing dropped failed"
expect "the no-drop smoke apply ends" idle theme_idle
expect_poll "a later apply that drops nothing clears the line" '[["smoke", "installed", "In use"]]' theme_row smoke
# A hand edit that keeps the package's name marks its row Changed by you while
# the panel stays open, and a click on the row applies the package again
# and clears the badge.
write_theme '{ "schemaVersion": 1, "name": "smoke", "tokens": { "palette": { "accent": "#12ab36" } } }'
expect_poll "a hand edit of the displayed package marks its row modified" '[["smoke", "installed", "In use", "Changed by you"]]' theme_row smoke
click_row smoke || fail "the click reapplying the modified smoke row failed"
expect_poll "reapplying the modified package clears its badge" '[["smoke", "installed", "In use"]]' theme_row smoke

# The gate holds every theme command, polling every 50 ms for at most
# 10 s, so the panel closes while its apply runs.
panel_gate="$sandbox/themes-panel-gate"
stand_in_vgshell "for _ in \$(seq 1 200); do [[ -e $(printf %q "$panel_gate") ]] && break; sleep 0.05; done"
click_row dawn || fail "the click on the installed dawn row failed"
expect_poll "the row shows the apply running" '[["dawn", "installed", "Applying"], ["dawn", "shipped", "Another theme with this name is used"]]' theme_row dawn
click_outside || fail "the click outside the themes panel failed"
expect_poll "a click outside closes the panel during the apply" closed panel_open
touch -- "$panel_gate"
expect_poll "the apply completes with the panel closed" '[]' theme_jobs
expect "the shortcut opens the themes panel" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
expect_poll "the reopened panel shows the apply's result" '[["dawn", "installed", "In use"], ["dawn", "shipped", "Another theme with this name is used"]]' theme_row dawn
expect "the theme changed while the panel was closed" dawn ipc smoke themeName

# The panel can display the retained result before its opening read ends.
# Read pending first: readData clears it synchronously before another read,
# so the final reading=false also excludes a newly pending read.
themes_browser_read_state() {
  local pending reading
  pending="$(ipc smoke readInstance service vgs.themes dataPending)" || return
  reading="$(ipc smoke readInstance service vgs.themes readingData)" || return
  printf '%s %s\n' "$pending" "$reading"
}
themes_read_failures=$failures
expect_poll "the panel's opening read ends before the held apply baseline" 'false false' themes_browser_read_state
((failures == themes_read_failures)) || return 1

# A panel reopened while its apply runs reads the apply from last, and the
# result it waits for carries a target state no code of the panel names.
# The same gate holds the stand-in.
novel_gate="$sandbox/themes-novel-gate"
novel='{"state":"partial","shell":"unchanged","targets":[{"name":"smoke-novel","state":"smoke-state","reason":"smoke-reason"}],"theme":"vgs","reason":null}'
stand_in_vgshell "for _ in \$(seq 1 200); do [[ -e $(printf %q "$novel_gate") ]] && break; sleep 0.05; done
if [[ \${2:-} == apply ]]; then printf '%s\\n' $(printf %q "$novel"); exit 3; fi"
if ! novel_data_revision="$(ipc smoke readInstance service vgs.themes dataRevision)"; then
  fail "the held apply browser revision baseline could not be read"
  return 1
fi
if ! novel_data_text="$(ipc smoke readInstance service vgs.themes dataText)"; then
  fail "the held apply browser snapshot baseline could not be read"
  return 1
fi
novel_data_unchanged() {
  [[ $(ipc smoke readInstance service vgs.themes dataText) == "$novel_data_text" ]] && echo unchanged || echo changed
}
click_row vgs || fail "the click on the vgs row failed"
expect_poll "the vgs row shows its apply running" '[["vgs", "shipped", "Applying"]]' theme_row vgs
expect "a held apply leaves the browser data revision unchanged" "$novel_data_revision" ipc smoke readInstance service vgs.themes dataRevision
expect "a held apply leaves the browser data unchanged" unchanged novel_data_unchanged
click_outside || fail "the click outside the themes panel failed"
expect_poll "the panel closes during the vgs apply" closed panel_open
expect "the shortcut opens the themes panel" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
expect_poll "the panel reopened during the apply reads it from last" True panel_label "Applying vgs"
touch -- "$novel_gate"
expect_poll "the reopened panel shows a target state it names nowhere" '[["vgs", "shipped", "smoke-novel: VGS could not tell why. Check the app settings and apply the theme again."]]' theme_row vgs
expect "the panel drops the running apply once it ends" False panel_label "Applying vgs"

restore_vgshell
click_row vgs || fail "the click on the vgs row with the real runner failed"
expect_poll "the vgs row applied by the real runner is displayed with no problem" '[["vgs", "shipped", "In use"]]' theme_row vgs
expect_poll "the vgs package is displayed again" vgs ipc smoke themeName
rm -rf -- "${installed:?}/dawn" "${repo:?}/themes/dawn"
click_outside || fail "the click closing the themes panel failed"
expect_poll "the themes panel closes" closed panel_open
# ---- end vgs.themes ---------------------------------------------------------

# ---- vgs.themes watches: inotify instances per installed package ---------
# The service's watches cost a fixed number of inotify instances however
# many packages and images are installed (VGS-2218): helper/watch.py holds
# one for every folder, where the bd17c06bf service held one FileView, so
# one instance, per package entry and per image. With the themes panel
# open, so the service has read every package and image, the block counts
# the inotify descriptors (anon_inode:inotify links under /proc/PID/fd) of
# the shell and every descendant, the helper among them, with none of
# watch_k copies installed and with all of them, each with three images.
# The budget is no instance per installed package: the two totals are
# equal. The control is the bd17c06bf Service.qml in this sandbox's tree,
# counted the same way with the same copies, which the budget must refuse.
# Each total is read once the panel's read lists every copy and its
# images, the service reads nothing and no theme job runs.
watch_k=8
# The tree's inotify holders: with `total`, the descriptor total, then
# each holder as PID:COUNT:COMM; with `helpers`, how many watch helpers
# run in it. A shell pid that cannot be read answers `unreadable`.
shell_tree() { # total|helpers
  python3 - "$shell_qs_pid" "$1" <<'PY'
import os, sys
root, mode = int(sys.argv[1]), sys.argv[2]
pending, seen, holders, helpers = [root], set(), [], 0
while pending:
    pid = pending.pop()
    if pid in seen:
        continue
    seen.add(pid)
    try:
        for task in os.listdir(f"/proc/{pid}/task"):
            with open(f"/proc/{pid}/task/{task}/children") as f:
                pending.extend(int(child) for child in f.read().split())
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            args = f.read().split(b"\0")
        with open(f"/proc/{pid}/comm") as f:
            comm = f.read().strip()
        count = 0
        for fd in os.listdir(f"/proc/{pid}/fd"):
            try:
                count += os.readlink(f"/proc/{pid}/fd/{fd}") == "anon_inode:inotify"
            except FileNotFoundError:
                pass
    except (FileNotFoundError, ProcessLookupError):
        if pid == root:
            print("unreadable")
            sys.exit(0)
        continue
    # The plugin runs from its scan snapshot, ROOT/<revision>/helper/watch.py.
    helpers += any(arg.endswith(b"/helper/watch.py") for arg in args)
    if count:
        holders.append((pid, count, comm))
if mode == "helpers":
    print(helpers)
else:
    print(sum(count for _, count, _ in holders), " ".join(f"{pid}:{count}:{comm}" for pid, count, comm in holders))
PY
}
# The budget, judged on two `shell_tree total` readings: within when the
# total with every copy installed equals the total with none, over=N
# otherwise.
inotify_budget() { # NONE ALL
  local none="${1%% *}" all="${2%% *}"
  [[ $none =~ ^[0-9]+$ && $all =~ ^[0-9]+$ ]] || { echo "unreadable none=$1 all=$2"; return; }
  if (( all == none )); then echo within; else echo "over=$(( all - none ))"; fi
}
inotify_budget_kind() { local verdict; verdict="$(inotify_budget "$1" "$2")"; echo "${verdict%%=*}"; }
# The copies' cards and images the service's data lists: `CARDS IMAGES`.
watch_copies_seen() {
  ipc smoke readInstance service vgs.themes dataText | py_reply 'import json,sys
d = json.loads(json.load(sys.stdin))
cards = sum(1 for c in d["cards"] if c["name"].startswith("watchcount-"))
images = sum(1 for i in (d["images"]["images"] or []) if (i.get("theme") or "").startswith("watchcount-"))
print(cards, images)'
}
watch_copies_install() {
  local i dir
  for i in $(seq 1 "$watch_k"); do
    dir="$sandbox/watchcount-$i"
    mkdir -p -- "$dir/backgrounds"
    printf '{ "schemaVersion": 1, "name": "watchcount-%s", "tokens": {} }\n' "$i" >"$dir/theme.json"
    solid_png "$dir/backgrounds/a.png" 16 9 200 40 40
    solid_png "$dir/backgrounds/b.png" 16 9 40 200 40
    solid_png "$dir/backgrounds/c.png" 16 9 40 40 200
    mv -T -- "$dir" "$installed/watchcount-$i"
  done
}
watch_copies_remove() { local i; for i in $(seq 1 "$watch_k"); do rm -r -- "${installed:?}/watchcount-$i"; done; }
# watch_settled LABEL CARDS IMAGES: the panel's read lists that many
# copies and images, no read runs and no theme job waits.
watch_settled() {
  expect_poll "$1: the service lists $2 copies and $3 of their images" "$2 $3" watch_copies_seen
  expect_poll "$1: the service reads nothing" false ipc smoke readInstance service vgs.themes readingData
  expect "$1: no theme job runs" idle theme_idle
}
# Rebuild every vgs.themes instance after swapping the watcher source,
# with the panel closed.
service_qml="$repo/shell/plugins/vgs.themes/Service.qml"
watch_service() { # LABEL ACTION [ARG...]
  local label="$1" before
  shift
  before="$(builds)" || { fail "$label: buildCount unreadable"; return 1; }
  "$@" || { fail "$label: the source could not be changed"; return 1; }
  rescan "a rescan builds $label"
  expect_poll "$label rebuilds every vgs.themes instance" "$((before + themes_instances))" builds
  expect "the follow the rescan for $label queued ends" idle theme_idle
}
watch_checkpoint="$sandbox/Service.qml.watch.real"
watch_mutant="$sandbox/Service.qml.watch.vgs2198"
cp -p -- "$service_qml" "$watch_checkpoint"
expect "the shortcut opens the themes panel for the watch count" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
expect_poll "the themes panel opens for the watch count" open panel_open
expect "one watch helper runs in the shell's tree" 1 shell_tree helpers
watch_settled "with no copy installed" "0" "0"
watch_none="$(shell_tree total)"
watch_copies_install
watch_settled "with $watch_k copies installed" "$watch_k" "$((watch_k * 3))"
watch_all="$(shell_tree total)"
ok "themes watch: shell tree inotify none=[$watch_none] all=[$watch_all] copies=$watch_k"
expect "the shell's inotify instances grow by none for $watch_k installed packages" within inotify_budget "$watch_none" "$watch_all"
click_outside || fail "the click closing the themes panel before the watch control failed"
expect_poll "the themes panel closes before the watch control" closed panel_open
if git -C "$source_repo" show bd17c06bf:shell/plugins/vgs.themes/Service.qml >"$watch_mutant"; then
  watch_service "the VGS-2198 watch control" publish_theme_source "$service_qml" "$watch_checkpoint" "$watch_mutant"
  expect "the shortcut opens the themes panel on the watch control" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
  expect_poll "the watch control's panel opens" open panel_open
  expect "the watch control runs no watch helper" 0 shell_tree helpers
  watch_settled "the watch control with $watch_k copies installed" "$watch_k" "$((watch_k * 3))"
  watch_control_all="$(shell_tree total)"
  watch_copies_remove
  watch_settled "the watch control with no copy installed" "0" "0"
  watch_control_none="$(shell_tree total)"
  ok "themes watch control: shell tree inotify none=[$watch_control_none] all=[$watch_control_all] copies=$watch_k verdict=$(inotify_budget "$watch_control_none" "$watch_control_all")"
  expect "control: the budget refuses the VGS-2198 service's instances per package" over inotify_budget_kind "$watch_control_none" "$watch_control_all"
  click_outside || fail "the click closing the watch control's panel failed"
  expect_poll "the watch control's panel closes" closed panel_open
  watch_service "the restored watch service" restore_theme_source
else
  fail "the VGS-2198 Service.qml could not be read from $source_repo"
  watch_copies_remove
fi
expect_poll "the restored service runs one watch helper" 1 shell_tree helpers
# ---- end vgs.themes watches -------------------------------------------------

# ---- vgs.themes wallpaper: the theme's background image ------------------
# The background kind of vgs.themes, built on every screen since the
# harness started, and the panel's wallpaper section. An installed package
# ships three generated images: a.png, twice the largest current monitor
# mode, b.png and c.png. What the background draws is read back from its Image on the
# first screen through the probe's `images`, and the surface the host maps
# from the compositor: none while no image is drawn, one per screen while
# one is. The panel is read back through the labels it draws and clicked
# through its icon buttons. The first screen requests its mode in device
# pixels at the scale the sandbox holds. A second Wayland monitor
# draws an image set on it alone while the first screen draws `current`. A
# copy of the shared state reader that ignores `screens`, one that never
# reloads the state file and a copy of the background that is always shown
# are the block's controls.
# The block ends its own assertions with vgs applied, Black current and the
# plugin disabled. The boundary restores the incoming selection and flags.
scenic="$installed/scenic"
mkdir -p -- "$scenic/backgrounds"
printf '%s\n' '{ "schemaVersion": 1, "name": "scenic", "tokens": {} }' >"$scenic/theme.json"
plain="$installed/plain"
mkdir -p -- "$plain"
printf '%s\n' '{ "schemaVersion": 1, "name": "plain", "tokens": {} }' >"$plain/theme.json"
vgs_black="$repo/themes/vgs/backgrounds/black.png"
read -r scenic_w scenic_h < <(hypr -j monitors | py_reply 'import json,sys; monitors=json.load(sys.stdin); print(max(m["width"] for m in monitors) * 2, max(m["height"] for m in monitors) * 2)') || { fail "the scenic background size could not be derived from the monitors"; exit 1; }
solid_png "$scenic/backgrounds/a.png" "$scenic_w" "$scenic_h" 200 40 40
solid_png "$scenic/backgrounds/b.png" 64 36 40 40 200
solid_png "$scenic/backgrounds/c.png" 48 48 40 200 40
vgshell_theme() { "${shell_env[@]}" "$repo/bin/vgshell" theme "$@"; }
# What the first screen's background draws, as background_image_on in
# harness.sh reads it. background_covers: whether the image decoded to
# cover its box and smaller than the generated oversized file.
background_image() { background_image_on "$screen_name"; }
background_covers() { ipc smoke images "background:$screen_name" vgs.themes | py_reply 'import json,sys; file_w,file_h=(int(v) for v in sys.argv[1:3]); _,_,box,size,*_=json.load(sys.stdin)[0]; print(box[0] > 0 and size[0] >= box[0] and size[1] >= box[1] and size[0] < file_w and size[1] < file_h)' "$scenic_w" "$scenic_h"; }
background_link() { if [[ -L $bg_state/background ]]; then readlink -- "$bg_state/background"; else echo absent; fi; }
# The drawn image's decoded width over its height, to one decimal place;
# `images=<n>` while the background draws other than one image.
background_ratio() { ipc smoke images "background:$screen_name" vgs.themes | py_reply 'import json,sys; r=json.load(sys.stdin); print("%.1f" % (r[0][3][0] / r[0][3][1]) if len(r)==1 else "images=%d" % len(r))'; }
screen_listed() { hypr -j monitors | py_reply 'import json,sys; print(any(m["name"] == sys.argv[1] for m in json.load(sys.stdin)))' "$1"; }
# The state file's current image and the image it remembers for scenic, as
# JSON, null for none or no file.
bg_current() { if [[ -e $bg_state/backgrounds.json ]]; then python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["current"]))' "$bg_state/backgrounds.json"; else echo null; fi; }
bg_remembered() { python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["themes"].get("scenic")))' "$bg_state/backgrounds.json"; }
# Whether the panel's icon button LABEL can be clicked: enabled or disabled.
wallpaper_button() { [[ $(ipc smoke labelledGeometry panel vgs.themes IconButton "$1") != absent ]] && echo enabled || echo disabled; }
# click_wallpaper LABEL: one click on the centre of the panel's icon button
# LABEL, polled for up to 5 s while a running step disables it.
click_wallpaper() {
  local rect=absent cx cy
  for _ in $(seq 1 25); do
    ipc smoke revealText panel vgs.themes IconButton "$1" >/dev/null
    rect="$(themes_item_box IconButton "$1")" && [[ $rect != absent ]] && break
    sleep 0.2
  done
  [[ $rect != absent ]] || return 1
  read -r cx cy < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$rect")
  [[ $cx -ge 0 && $cy -ge 0 && $cx -lt $mon_w && $cy -lt $mon_h ]] || return 1
  click "$cx" "$cy"
}

expect "the vgs.themes background is built with vgs applied" "$vgs_black ready" background_image
expect "the host maps a surface for the shipped Black image" "$monitors" layer_count vgs:background
expect "a package with backgrounds applies" "ok theme=scenic state=applied shell=applied" vgshell_theme apply scenic
expect "the apply links the package's first image" "$scenic/backgrounds/a.png" background_link
expect_poll "the background draws the applied package's first image" "$scenic/backgrounds/a.png ready" background_image
expect_poll "the host maps one surface per screen once the image is drawn" "$monitors" layer_count vgs:background
expect "the image is decoded to cover the screen, not at the file's size" True background_covers
# The background requests device pixels. The held mode, or the live mode
# without a hold, supplies the expectation independently of Qt's screen.
screen_state="$(base_mode_scale "$screen_name")" || { fail "the first screen's mode and scale are unreadable"; screen_state=unread; }
screen_mode="${screen_state% scale=*}"
[[ $screen_mode =~ ^[1-9][0-9]*x[1-9][0-9]*$ ]] || { fail "the first screen reads no sized mode"; screen_mode=unread; }
expect_poll "the background requests the screen's device size" "$screen_mode" background_source_size "$screen_name"

# Control: a background that requests one pixel across fails the same
# device-size assertion at either sandbox scale.
themes_publish_control themes-background-one-pixel
rescan "a rescan builds the background device-size control"
expect_poll "the background size control is the discovered source" "$themes_control_dir" themes_source_dir
expect_poll "the background size control draws the prepared image" "$scenic/backgrounds/a.png ready" background_image
expect_poll "the background size control requests one pixel across" "1x${screen_mode#*x}" background_source_size "$screen_name"
background_size_control_failures() {
  (failures=0 behaviour_failures=0
  expect "the one-pixel background requests the screen's device size" "$screen_mode" background_source_size "$screen_name" >"$sandbox/background-size-control.log"
  printf '%s\n' "$failures")
}
expect "control: the device-size assertion refuses the one-pixel background" 1 background_size_control_failures
themes_release_control
rescan "a rescan restores the background device size"
expect_poll "the bundled plugin is the discovered source after the background size control" "$themes_bundled_dir" themes_source_dir
expect_poll "the restored background requests the screen's device size" "$screen_mode" background_source_size "$screen_name"
expect "the follow after the background size controls ends" idle theme_idle

# The f7eb2b1 writer's shape: a cross-theme current with no screens key.
# Restart that saved state, then fail its first decode. Restoring the exact
# original stat leaves content stamping unchanged, so only a published set
# can recover the running instance. Each CLI target must do so.
cross="$installed/cross"
mkdir -p -- "$cross/backgrounds"
printf '%s\n' '{"schemaVersion":1,"name":"cross","tokens":{}}' >"$cross/theme.json"
cp -p -- "$scenic/backgrounds/c.png" "$cross/backgrounds/saved.png"
cp -p -- "$cross/backgrounds/saved.png" "$sandbox/cross-readable.png"
expect "the applied theme remembers its chosen fallback" "ok background=b.png theme=scenic path=$scenic/backgrounds/b.png" vgshell_theme background set "$scenic/backgrounds/b.png"
expect "a different theme supplies the saved current" "ok background=saved.png theme=cross path=$cross/backgrounds/saved.png screen=*" vgshell_theme background set "$cross/backgrounds/saved.png" --every-screen
expect_poll "the cross-theme saved image draws" "$cross/backgrounds/saved.png ready" background_image
expect "the saved document has no screens key" False python3 -c 'import json,sys; print("screens" in json.load(open(sys.argv[1])))' "$bg_state/backgrounds.json"
stop_shell
start_shell "$repo" "$sandbox/wallpaper-legacy-restart.log"
expect_poll "restart draws the old cross-theme document without screens" "$cross/backgrounds/saved.png ready" background_image
expect_poll "restart maps the cross-theme image" "$monitors" layer_count vgs:background
# Control: refusing an absent optional screens key must fail these same
# saved-image assertions, rather than turn a valid document into no image.
themes_publish_control themes-reject-absent-screens
expected_errors+=('background: .*/backgrounds\.json malformed')
stop_shell
start_shell "$repo" "$sandbox/wallpaper-legacy-control.log"
expect_poll "the rejecting reader is the discovered source" "$themes_control_dir" themes_source_dir
expect_poll "the rejecting reader control draws no saved image" "- null" background_image
background_legacy_control_failures() {
  (failures=0 behaviour_failures=0
  expect "restart draws the old cross-theme document without screens" "$cross/backgrounds/saved.png ready" background_image >"$sandbox/background-legacy-control.log"
  expect "restart maps the cross-theme image" "$monitors" layer_count vgs:background >>"$sandbox/background-legacy-control.log"
  printf '%s\n' "$failures")
}
expect "control: saved-image assertions reject the reader without optional screens" 2 background_legacy_control_failures
themes_release_control
stop_shell
start_shell "$repo" "$sandbox/wallpaper-legacy-restored.log"
expect_poll "the bundled plugin is the discovered source after the rejecting reader" "$themes_bundled_dir" themes_source_dir
expect_poll "the restored reader draws the saved cross-theme image" "$cross/backgrounds/saved.png ready" background_image
expected_errors+=('background: file://.*/saved\.png\?.* unreadable' 'Background\.qml.*(Cannot open|Error decoding): file://.*/saved\.png')
for bg_set_target in current every screen; do
  stop_shell
  printf 'undecodable image\n' >"$cross/backgrounds/saved.png"
  start_shell "$repo" "$sandbox/wallpaper-failed-$bg_set_target.log"
  expect_poll "an undecodable saved current uses the chosen theme image ($bg_set_target)" "$scenic/backgrounds/b.png ready" background_image
  expect_poll "the fallback maps the background ($bg_set_target)" "$monitors" layer_count vgs:background
  expect_log "the failed saved path is logged ($bg_set_target)" 1 'background: file://.*/saved\.png\?.* unreadable'
  cp -p -- "$sandbox/cross-readable.png" "$cross/backgrounds/saved.png"
  bg_set_args=(); bg_set_suffix=""
  case "$bg_set_target" in
    every) bg_set_args=(--every-screen); bg_set_suffix=" screen=*" ;;
    screen) bg_set_args=(--screen "$screen_name"); bg_set_suffix=" screen=$screen_name" ;;
  esac
  expect "set publishes restored bytes after a failed decode ($bg_set_target)" "ok background=saved.png theme=cross path=$cross/backgrounds/saved.png$bg_set_suffix" vgshell_theme background set "$cross/backgrounds/saved.png" "${bg_set_args[@]}"
  expect_poll "set draws without restart after a failed decode ($bg_set_target)" "$cross/backgrounds/saved.png ready" background_image
  expect "setting the same image again succeeds ($bg_set_target)" "ok background=saved.png theme=cross path=$cross/backgrounds/saved.png$bg_set_suffix" vgshell_theme background set "$cross/backgrounds/saved.png" "${bg_set_args[@]}"
  expect_poll "the same image remains drawn ($bg_set_target)" "$cross/backgrounds/saved.png ready" background_image
done
# Missing saved bytes, including a removed remembered image, use the first
# image the applied package still lists. No migration or timer is needed.
stop_shell
rm -- "$cross/backgrounds/saved.png"
mv -- "$scenic/backgrounds/b.png" "$sandbox/scenic-b.png"
start_shell "$repo" "$sandbox/wallpaper-missing.log"
expect_poll "a missing saved image uses the theme's first image" "$scenic/backgrounds/a.png ready" background_image
expect_poll "the first-image fallback maps the background" "$monitors" layer_count vgs:background
expect_log "the missing saved path is logged" 1 'background: file://.*/saved\.png\?.* unreadable'
mv -- "$sandbox/scenic-b.png" "$scenic/backgrounds/b.png"
expect "the wallpaper regressions restore the first image on every screen" "ok background=a.png theme=scenic path=$scenic/backgrounds/a.png screen=*" vgshell_theme background set "$scenic/backgrounds/a.png" --every-screen
expect_poll "the restored current draws after the fallback cases" "$scenic/backgrounds/a.png ready" background_image
rm -r -- "$cross"

# Each screen draws its own entry in `screens`, else `current`: an image
# from the user folder set on a second monitor alone, which a step of
# `current` leaves in place. A screen whose own image cannot be read draws
# `current`: the image is removed and the monitor comes back, so a new
# background decodes the entry that `screens` keeps.
# Control: a sandbox copy of the state reader that ignores `screens` draws
# `current` on the second monitor.
second_output=SMOKE-SECOND
# second_bar_listed: whether the build records hold the second monitor's
# bar. A removal the compositor lists is not yet one the shell handled, so
# each removal below waits for the bar's records to go before the row goes
# on; the reading with the monitor present is that wait's control.
second_bar_listed() { ipc shell built | py_reply 'import json,sys; print(("bar:" + sys.argv[1]) in json.load(sys.stdin))' "$second_output"; }
expect "the nested compositor adds a second monitor" ok create_output "$second_output"
expect_poll "the second monitor is listed" True screen_listed "$second_output"
expect_poll "the second monitor's bar is in the build records" True second_bar_listed
expect_poll "the second monitor gets a background" "$scenic/backgrounds/a.png ready" background_image_on "$second_output"
expect_poll "the host maps the second monitor's background with the others" "$((monitors + 1))" layer_count vgs:background
user_bg="$home/.config/vgshell/backgrounds"
mkdir -p -- "$user_bg"
cp -- "$scenic/backgrounds/c.png" "$user_bg/own.png"
expect "set --screen gives the second monitor its own image" "ok background=own.png theme=- path=$user_bg/own.png screen=$second_output" vgshell_theme background set "$user_bg/own.png" --screen "$second_output"
expect_poll "the second monitor draws its own image" "$user_bg/own.png ready" background_image_on "$second_output"
expect "the first screen draws the current image beside it" "$scenic/backgrounds/a.png ready" background_image
expect "next moves the current image under a screen's own" "ok background=b.png theme=scenic path=$scenic/backgrounds/b.png" vgshell_theme background next
expect_poll "the first screen follows next" "$scenic/backgrounds/b.png ready" background_image
expect "the second monitor keeps its own image through next" "$user_bg/own.png ready" background_image_on "$second_output"
expect "previous moves the current image back" "ok background=a.png theme=scenic path=$scenic/backgrounds/a.png" vgshell_theme background previous
expect_poll "the first screen follows previous" "$scenic/backgrounds/a.png ready" background_image
themes_publish_control themes-ignore-own-screen
rescan "a rescan builds the control that ignores screens"
expect_poll "the control that ignores screens is the discovered source" "$themes_control_dir" themes_source_dir
expect_poll "the control draws the current image on the second monitor" "$scenic/backgrounds/a.png ready" background_image_on "$second_output"
themes_release_control
rescan "a rescan restores the reader of screens"
expect_poll "the bundled plugin is the discovered source after the screens control" "$themes_bundled_dir" themes_source_dir
expect_poll "the restored plugin draws the second monitor's own image" "$user_bg/own.png ready" background_image_on "$second_output"
expect "the follow after the screens rescans ends" idle theme_idle
expected_errors+=('background: file://.*/own\.png\?.* unreadable' 'Background\.qml.*Cannot open: file://.*/own\.png')
rm -- "$user_bg/own.png"
expect "the nested compositor removes the second monitor over its removed image" ok hypr output remove "$second_output"
expect_poll "the second monitor is gone before it comes back" False screen_listed "$second_output"
expect_poll "the second monitor's bar left the build records before it comes back" False second_bar_listed
expect "the nested compositor adds the second monitor back" ok create_output "$second_output"
expect_poll "a screen whose own image cannot be read draws the current image" "$scenic/backgrounds/a.png ready" background_image_on "$second_output"
expect_log "the background logs the unreadable own image" 1 'background: file://.*/own\.png\?.* unreadable'
# A screen's own entry that names the current image under the same stamp
# fails with it, and the screen follows the next readable `current`.
cp -- "$scenic/backgrounds/c.png" "$user_bg/same.png"
expected_errors+=('background: file://.*/same\.png\?.* unreadable' 'Background\.qml.*Cannot open: file://.*/same\.png')
expect "set makes a user-folder image current" "ok background=same.png theme=- path=$user_bg/same.png" vgshell_theme background set "$user_bg/same.png"
expect "set --screen gives the second monitor the current image as its own" "ok background=same.png theme=- path=$user_bg/same.png screen=$second_output" vgshell_theme background set "$user_bg/same.png" --screen "$second_output"
expect_poll "the second monitor draws its own entry that names the current image" "$user_bg/same.png ready" background_image_on "$second_output"
rm -- "$user_bg/same.png"
expect "the nested compositor removes the second monitor over its removed current image" ok hypr output remove "$second_output"
expect_poll "the second monitor is gone before it comes back again" False screen_listed "$second_output"
expect_poll "the second monitor's bar left the build records before it comes back again" False second_bar_listed
expect "the nested compositor adds the second monitor back again" ok create_output "$second_output"
expect_poll "an own entry equal to an unreadable current uses the theme image" "$scenic/backgrounds/a.png ready" background_image_on "$second_output"
expect "set makes a readable package image current" "ok background=a.png theme=scenic path=$scenic/backgrounds/a.png" vgshell_theme background set "$scenic/backgrounds/a.png"
expect_poll "a screen whose failed own entry named the old current draws the new current" "$scenic/backgrounds/a.png ready" background_image_on "$second_output"
expect "the nested compositor removes the second monitor" ok hypr output remove "$second_output"
expect_poll "the second monitor's background surface is gone" "$monitors" layer_count vgs:background
expect_poll "the removed second monitor is gone" False screen_listed "$second_output"
expect_poll "the second monitor's bar left the build records" False second_bar_listed
expect "next moves to the package's second image" "ok background=b.png theme=scenic path=$scenic/backgrounds/b.png" vgshell_theme background next
expect_poll "the background follows next" "$scenic/backgrounds/b.png ready" background_image
expect "previous moves back to the package's first image" "ok background=a.png theme=scenic path=$scenic/backgrounds/a.png" vgshell_theme background previous
expect_poll "the background follows previous" "$scenic/backgrounds/a.png ready" background_image
expect "next moves to the second image again" "ok background=b.png theme=scenic path=$scenic/backgrounds/b.png" vgshell_theme background next
expect "a package without backgrounds applies" "ok theme=plain state=applied shell=applied" vgshell_theme apply plain
expect "the link goes with a package without backgrounds" absent background_link
expect_poll "the background draws no image for it" "- null" background_image
expect_poll "the surface goes with the image" 0 layer_count vgs:background

# The panel's wallpaper section: the current image's name and a step to
# the next or the previous one through the theme capability, disabled
# while no image is current. It follows the CLI as well as its own clicks.
expect "the shortcut opens the themes panel" ok hypr dispatch 'hl.dsp.global("vgs.themes:panel")'
expect_poll "the themes panel opens for the wallpaper rows" open panel_open
expect_poll "the panel names no wallpaper while none is current" True panel_label None
expect "Next is disabled while no wallpaper is current" disabled wallpaper_button "Next wallpaper"
expect "Previous is disabled while no wallpaper is current" disabled wallpaper_button "Previous wallpaper"
expect "the package with backgrounds applies again under the open panel" "ok theme=scenic state=applied shell=applied" vgshell_theme apply scenic
expect_poll "the background draws the image next remembered" "$scenic/backgrounds/b.png ready" background_image
expect_poll "the surface comes back with the image" "$monitors" layer_count vgs:background
expect_poll "the panel follows the apply to the remembered wallpaper" True panel_label b.png
expect_poll "Next is enabled once a wallpaper is current" enabled wallpaper_button "Next wallpaper"
click_wallpaper "Next wallpaper" || fail "the click on Next wallpaper failed"
expect_poll "a click on Next draws the next wallpaper" "$scenic/backgrounds/c.png ready" background_image
expect_poll "the panel names the wallpaper Next moved to" True panel_label c.png
click_wallpaper "Previous wallpaper" || fail "the click on Previous wallpaper failed"
expect_poll "a click on Previous draws the wallpaper before" "$scenic/backgrounds/b.png ready" background_image
expect_poll "the panel names the wallpaper Previous moved to" True panel_label b.png
expect "the panel's step remembers its wallpaper for the package" '"b.png"' bg_remembered
# A step the runner refuses is shown as the panel's problem line: the row
# holds the theme lock, so the runner answers busy, and the wallpaper stays.
exec {wallpaper_lock}>>"$home/.config/vgshell/theme.lock"
flock "$wallpaper_lock"
click_wallpaper "Next wallpaper" || fail "the click on Next wallpaper under the held lock failed"
expect_poll "a refused step shows its reason" True panel_label "The wallpaper could not be changed. VGS is still changing a theme. Wait until it is finished."
expect "a refused step leaves the wallpaper" "$scenic/backgrounds/b.png ready" background_image
exec {wallpaper_lock}>&-
click_outside || fail "the click closing the themes panel after the wallpaper rows failed"
expect_poll "the themes panel closes after the wallpaper rows" closed panel_open

# The capability's background step, driven through the fixture: a step
# that is neither next nor previous is refused at once, a step's result is
# the runner's JSON line, and a runner that prints no result is answered as
# a failure.
stepped() { read_service themeStepped | py_reply 'import json,sys; r=json.loads(json.load(sys.stdin)); print(r["state"], r["background"], r["theme"], r["reason"])'; }
expect "enabling the fixture for the wallpaper step rows is allowed" ok ipc shell setPluginEnabled acme.probe true
expect_poll "the fixture service is back for the wallpaper step rows" True service_built
expect "background browser reads settle before the malformed step" idle theme_idle
expect "a malformed step is refused at once" 'refused: background="sideways" reason=malformed-step' probe theme-background sideways
expect "a malformed step queues nothing" '[]' theme_jobs
expect "the fixture steps to the next wallpaper" ok probe theme-background next
expect_poll "the step's result reaches the fixture" 1 read_service themeSteps
expect "the step's result is the runner's" "ok c.png scenic None" stepped
expect_poll "the background follows the fixture's step" "$scenic/backgrounds/c.png ready" background_image
expected_errors+=('theme: vgshell theme background reason=output-unreadable name=previous exit=2 ')
stand_in_vgshell 'echo "no result"; exit 2'
expect "a step whose runner prints no result is accepted" ok probe theme-background previous
expect_poll "the unreadable step reaches the fixture" 2 read_service themeSteps
expect "a step with no result is a failure with its reason" "failed None None output-unreadable" stepped
restore_vgshell
expect "disabling the fixture after the wallpaper step rows is allowed" ok ipc shell setPluginEnabled acme.probe false

# A state file the runner did not write is logged and draws nothing.
expected_errors+=('background: .*/backgrounds\.json malformed')
printf '{ nope\n' >"$bg_state/backgrounds.json.tmp" && mv -T -- "$bg_state/backgrounds.json.tmp" "$bg_state/backgrounds.json"
expect_poll "a malformed state file draws no image" "- null" background_image
expect_poll "a malformed state file maps no surface" 0 layer_count vgs:background
expect_log "the background logs the malformed state file" 1 'background: .*/backgrounds\.json malformed'
rm -- "$bg_state/backgrounds.json"
expect "the package applies over a removed state file" "ok theme=scenic state=unchanged shell=unchanged" vgshell_theme apply scenic
expect_poll "the rewritten state file draws the first image again" "$scenic/backgrounds/a.png ready" background_image

# Control: a sandbox copy of the state reader that never reads on a change
# keeps drawing the image it read when it was built after next moves on.
# The real reader followed next within expect_poll's first polls above, so
# two seconds is ample for it.
themes_publish_control themes-skip-wallpaper-reload
control_builds="$(builds)" || { fail "buildCount unreadable before the unwatched control"; control_builds=0; }
rescan "a rescan builds the unwatched control"
expect_poll "the control rebuilds every vgs.themes instance" "$((control_builds + themes_instances))" builds
expect_poll "the unwatched control is the discovered source" "$themes_control_dir" themes_source_dir
expect "the follow the rescan queued ends before the row's theme command" idle theme_idle
expect "the control draws the current image when built" "$scenic/backgrounds/a.png ready" background_image
expect "next moves on under the control" "ok background=b.png theme=scenic path=$scenic/backgrounds/b.png" vgshell_theme background next
sleep 2
expect "the unwatched control keeps drawing the image it was built with" "$scenic/backgrounds/a.png ready" background_image
themes_release_control
rescan "a rescan restores the plugin"
expect_poll "the bundled plugin is the discovered source after the unwatched control" "$themes_bundled_dir" themes_source_dir
expect_poll "the restored plugin draws the current image" "$scenic/backgrounds/b.png ready" background_image
expect "the follow the restoring rescan queued ends" idle theme_idle

# Two state changes that land back to back draw the later one. The row
# does not force the second change into the first one's read; it pins that
# the last state wins.
bg_state_names "$scenic/backgrounds/a.png"; bg_state_names "$scenic/backgrounds/c.png"
expect_poll "back-to-back state changes draw the later image" "$scenic/backgrounds/c.png ready" background_image
# An image replaced under its name is decoded again once its package
# applies again: the monitor-derived a.png becomes a 16:9 image.
scenic_ratio="$(python3 -c 'import sys; print("%.1f" % (int(sys.argv[1]) / int(sys.argv[2])))' "$scenic_w" "$scenic_h")"
expect "the package applies over the hand-written state" "ok theme=scenic state=unchanged shell=unchanged" vgshell_theme apply scenic
expect_poll "the package's first image is drawn at its monitor-derived shape" "$scenic_ratio" background_ratio
cp -- "$scenic/backgrounds/b.png" "$scenic/backgrounds/a.png.tmp" && mv -T -- "$scenic/backgrounds/a.png.tmp" "$scenic/backgrounds/a.png"
expect "the package applies over its replaced image" "ok theme=scenic state=unchanged shell=unchanged" vgshell_theme apply scenic
expect_poll "the replaced image is decoded again at its 16:9 shape" 1.8 background_ratio

# Control: a sandbox copy of the background that is always shown maps the
# host's surface, drawing only its colour, when no image is current.
themes_publish_control themes-background-always-shown
control_builds="$(builds)" || { fail "buildCount unreadable before the always-shown control"; control_builds=0; }
rescan "a rescan builds the always-shown control"
expect_poll "the always-shown control rebuilds every vgs.themes instance" "$((control_builds + themes_instances))" builds
expect_poll "the always-shown control is the discovered source" "$themes_control_dir" themes_source_dir
expect "the follow the always-shown rescan queued ends" idle theme_idle
expect "plain applies under the always-shown control" "ok theme=plain state=applied shell=applied" vgshell_theme apply plain
expect_poll "the always-shown control draws no image" "- null" background_image
expect "the always-shown control maps a surface with no image" "$monitors" layer_count vgs:background
themes_release_control
rescan "a rescan restores the plugin after the always-shown control"
expect_poll "the bundled plugin is the discovered source after the always-shown control" "$themes_bundled_dir" themes_source_dir
expect_poll "the restored plugin maps no surface with no image" 0 layer_count vgs:background
# A rescan queues follow; the read-only prefix row applies vgs next and can meet the theme lock while follow still runs.
expect "the follow after the restored plugin rescan queued ends" idle theme_idle

expect "vgs applies after the no-image rows" "ok theme=vgs state=applied shell=applied" vgshell_theme apply vgs
expect_poll "Black is current before the boundary" "\"$vgs_black\"" bg_current
expect "the watch helper runs before the plugin is disabled" 1 shell_tree helpers
expect "vgshell plugin disable takes the themes panel and background away" ok "${shell_env[@]}" "$repo/bin/vgshell" plugin disable vgs.themes
expect_poll "every vgs.themes instance is gone" False record_exists vgs.themes
# The engine ends a destroyed service's Process, so no watch helper outlives
# the service.
expect_poll "the watch helper ends with the disabled service" 0 shell_tree helpers
# Disabling the plugin queues a scan and follow; the next row's apply must not race that theme lock.
expect "the follow after disabling the themes plugin ends" idle theme_idle
rm -r -- "$scenic" "$plain"
# ---- end vgs.themes wallpaper -----------------------------------------------

# User readability advice passes through the real apply, completion IPC
# and notifier. Wait for notify-send to end before counting cards, so a
# second send cannot hide behind an early first-card reading.
# The suppressed-send and duplicate-on-finish controls keep the apply.
theme_notice_pkg="$installed/faint-user"
theme_notice_source="$sandbox/faint-user-source"
mkdir -p -- "$theme_notice_source"
printf '%s\n' '{"schemaVersion":1,"name":"faint-user","displayName":"Faint User","tokens":{"color":{"textFaint":"#000000"}}}' >"$theme_notice_source/theme.json"
"${shell_env[@]}" git -c core.hooksPath=/dev/null init --quiet "$theme_notice_source"
"${shell_env[@]}" git -C "$theme_notice_source" add theme.json
"${shell_env[@]}" git -c core.hooksPath=/dev/null -c commit.gpgsign=false -c user.name=Smoke -c user.email=smoke@example.invalid -C "$theme_notice_source" commit --quiet -m fixture
theme_notice_rows() {
  ipc smoke modelRows vgs.notifications rows app,summary,body,leaving | py_reply 'import json,sys
rows=json.load(sys.stdin)
print(json.dumps([[r[1],r[2]] for r in rows if r[0] == "VGS" and r[3] == ""]) if isinstance(rows,list) else "absent")'
}
theme_notice_count() { theme_notice_rows | py_reply 'import json,sys; rows=json.load(sys.stdin); print(len(rows) if isinstance(rows,list) else "absent")'; }
theme_notice_evidence() {
  theme_notice_rows | py_reply 'import json,re,sys
rows=json.load(sys.stdin)
lines=rows[0][1].splitlines() if isinstance(rows,list) and len(rows)==1 else []
print(1<=len(lines)<=2 and rows[0][0]=="Faint User: some text may be hard to read" and lines[0]=="2 text styles affected.")'
}
theme_notice_assertion_failures() {
  (failures=0 behaviour_failures=0
  expect "one notice carries the failed role count" True theme_notice_evidence >"$sandbox/theme-notice-control.log"
  printf '%s\n' "$failures")
}
notes_on "theme readability"
theme_notice_add() {
  local status=0
  vgshell_theme add "$theme_notice_source" >"$sandbox/theme-notice-add.log" || status=$?
  printf '%s\n' "$status"
}
expect "the user theme adds" 0 theme_notice_add
expect_poll "the add notifier completes its send" 0 ipc smoke themeNoticeRuns
expect_poll "the add notice names its theme once and counts its faint role and the hover outline" True theme_notice_evidence
notes_first_card "the theme add readability notice"
notes_clear "theme add readability"
expect "the probe enables for the readability notice" ok ipc shell setPluginEnabled acme.probe true
expect_poll "the readability probe is built" True service_built
expect "reads settle before the readability apply" idle theme_idle
expect "the user theme applies through the capability" ok probe theme-apply faint-user
expect_poll "the user apply completes" 1 applies
expect_poll "the notifier completes its send" 0 ipc smoke themeNoticeRuns
expect_poll "one notice counts the failed roles" True theme_notice_evidence
expect_poll "the faint user theme remains applied" '"faint-user"' theme_member current
notes_first_card "the theme readability notice"
notes_clear "theme readability"

# Keep the real theme apply and withhold only its completion call to this shell.
printf -v theme_notice_no_delivery 'qs() {
  if [[ $# -eq 8 && $1 == ipc && $2 == --pid && $3 == %q && $4 == call &&
        $5 == shell && $6 == themeCompleted && $7 == apply ]]; then
    return 1
  fi
  command qs "$@"
}
export -f qs\n' "$shell_qs_pid"
stand_in_vgshell "$theme_notice_no_delivery" || { fail "the theme completion control was not installed"; return 1; }
expect "the suppressed-notice apply still runs" ok probe theme-apply faint-user
expect_poll "the suppressed-notice apply completes" 2 applies
expect "the suppressed notice leaves no send running" 0 ipc smoke themeNoticeRuns
expect "the suppressed notice leaves no card" 0 theme_notice_count
expect "the notice assertion rejects suppressed delivery" 1 theme_notice_assertion_failures
expect "suppressed delivery keeps the user theme applied" '"faint-user"' theme_member current
restore_vgshell

# Qt caches directory listings. Build the finish control in a fresh
# directory and lend it the real hub through the existing runner reader.
theme_notice_tree="$sandbox/tree-themes-duplicate-completion"
theme_notice_control="$theme_notice_tree/shell"
if ! mkdir -- "$theme_notice_tree" ||
    ! mkdir -p -- "$theme_notice_control/Core" ||
    ! ln -s -- "$repo/shell/Commons" "$theme_notice_control/Commons" ||
    ! cp -- "$repo/shell/Core/ThemeRunner.qml" "$theme_notice_control/Core/ThemeRunner.qml" ||
    ! python3 -B "$repo/scripts/smoke/mutate.py" themes-duplicate-completion "$sandbox"; then
  fail "the duplicate-on-finish runner control could not be prepared"
  return 1
fi
expect "the duplicate-on-finish runner builds" ok ipc smoke runnerLoad "$theme_notice_control/Core/ThemeRunner.qml"
expect "the duplicate-on-finish runner applies the user theme" ok ipc smoke runnerCall apply faint-user
expect_poll "the duplicate-on-finish apply completes" 1 ipc smoke runnerAnswered apply
expect_poll "both duplicate notifier sends complete" 0 ipc smoke themeNoticeRuns
expect_poll "the finish control produces two notices" 2 theme_notice_count
expect "the one-notice assertion rejects duplicate delivery" 1 theme_notice_assertion_failures
expect "the duplicate control runner is destroyed" ok ipc smoke runnerDrop
rm -r -- "$theme_notice_tree"
notes_clear "theme readability control"

expect "a passing shipped theme applies after the controls" ok probe theme-apply vgs
expect_poll "the passing apply completes" 3 applies
expect "a passing theme creates no notice" 0 theme_notice_count
expect "the passing theme leaves no notifier send" 0 ipc smoke themeNoticeRuns
expect_poll "the passing theme is displayed" '"vgs"' theme_member current
expect "the readability probe disables" ok ipc shell setPluginEnabled acme.probe false
notes_off "theme readability"
expect "the final readability scans settle" idle theme_idle
rm -r -- "$theme_notice_pkg" "$theme_notice_source"
