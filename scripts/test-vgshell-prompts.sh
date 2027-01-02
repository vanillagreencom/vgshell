#!/usr/bin/env bash
# Controls for the questions bin/vgshell asks on a terminal before it adds or
# removes: the git URL `plugin add` and `theme add` ask for with gum input
# when the command line names none, the prompt the core floating TUIs
# `core/plugin-add` and `core/theme-add` show, the question `plugin add` asks
# after it says how the plugin lands, and the question `plugin remove` asks
# before it deletes, which the Settings window's Remove button shows in its
# floating TUI. Each terminal row runs vgshell on a pseudo-terminal script(1) opens, with the answer typed on it.
# gum is a stub ahead of the host's PATH that records its argv and prints
# the line typed on the terminal, or exits 130 on `cancel`; a row that
# needs no gum runs on a PATH without one. Without script(1) the suite
# exits 77.
#
# Each control runs the row its rule serves against a copy of the tree
# with that rule removed from bin/vgshell, and that row must fail.
set -euo pipefail

# shellcheck source=scripts/vgshell-rows.sh
source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/vgshell-rows.sh"
command -v script >/dev/null || { echo "test-vgshell-prompts: status=not-measured missing=script"; exit 77; }

theme_tree
stubs="$tmp/prompt-stubs"; mkdir -p "$stubs"
gum_args="$tmp/gum-args"
cat >"$stubs/gum" <<EOF
#!/bin/sh
case "\${1:-}" in
  input)
    printf '%s\n' "\$@" >"$gum_args.input"
    IFS= read -r line </dev/tty
    [ "\$line" = cancel ] && exit 130
    printf '%s\n' "\$line"
    ;;
  confirm)
    printf '%s\n' "\$@" >"$gum_args.confirm"
    IFS= read -r line </dev/tty
    [ "\$line" = cancel ] && exit 130
    case "\$line" in y|Y|yes|YES|Yes) exit 0 ;; *) exit 1 ;; esac
    ;;
  *)
    exit 2
    ;;
esac
EOF
chmod +x "$stubs/gum"
prompt_path="$stubs:$base_path"
# The PATH without gum: only what bin/vgshell runs before it looks gum up, and
# script(1), which on_terminal starts through it.
bare_path="$tmp/bare-path"; mkdir -p "$bare_path"
for tool in bash readlink dirname script; do
  found="$(command -v "$tool")" || { echo "test-vgshell-prompts: status=not-measured missing=$tool"; exit 77; }
  ln -s -- "$(readlink -f -- "$found")" "$bare_path/$tool"
done
check "the rows' gum is the stub and the bare PATH has none" test "$(PATH="$prompt_path" command -v gum):$(PATH="$bare_path" command -v gum || echo none)" == "$stubs/gum:none"

source_repo probe "$(manifest acme.probe 0.1.0)"
source_repo widget "$(manifest acme.widget 0.1.0 ', "kinds": ["service", "bar-widget"], "entryPoints": { "service": "Service.qml", "bar-widget": "Service.qml" }')"
theme_source moss "$(doc moss)"

# term BIN ANSWER ARGS...: vgshell BIN on a terminal with the stub gum ahead.
term() { local bin="$1"; shift; INST_BIN="$bin" INST_PATH="$prompt_path" on_terminal "$@"; }
out_has() { tr -d '\r' <"$tmp/out" | grep -qxF -- "$1"; }
out_holds() { tr -d '\r' <"$tmp/out" | grep -qF -- "$1"; }
gum_asked() { [[ "$(cat -- "$gum_args.input" 2>/dev/null)" == "$(printf '%s\n' input --padding "0 0 0 3" --prompt "$1" --placeholder https://)" ]]; }
gum_confirmed() { [[ "$(cat -- "$gum_args.confirm" 2>/dev/null)" == "$(printf '%s\n' confirm "${confirm_margins[@]}" --default=false -- "$(confirm_prompt "$1")")" ]]; }
installed() { [[ -f $cfg/vgshell/plugins/acme.probe/manifest.json ]]; }
theme_file() { [[ -f $cfg/vgshell/theme.json ]]; }
# A fresh configuration directory per row; add_probe installs the fixture
# into it, the URL on the command line. The question and what follows it
# share a line: the terminal echoes the typed answer before the question
# is asked, so no newline follows the question.
fresh_cfg() { config_count=$((config_count + 1)); cfg="$tmp/cfg-$config_count"; rm -f -- "$gum_args".*; }
add_probe() { INST_BIN="$1" inst "the fixture installs for a remove row" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/probe.git" >/dev/null; }
widget_installed() { [[ -f $cfg/vgshell/plugins/acme.widget/manifest.json ]]; }
add_moss() { "${base_env[@]}" PATH="$prompt_path" XDG_CONFIG_HOME="$cfg" XDG_RUNTIME_DIR="$rt_empty" "$1" theme add "$tmp/tsrc/moss.git" >/dev/null 2>"$tmp/err" </dev/null; }
run_theme_add_arg() {
  local bin="$1" status=0 out
  set +e
  out="$("${base_env[@]}" PATH="$prompt_path" XDG_CONFIG_HOME="$cfg" XDG_RUNTIME_DIR="$rt_empty" "$bin" theme add "$tmp/tsrc/moss.git" 2>"$tmp/err" </dev/null)"
  status=$?
  set -e
  printf '%s\n' "$out" >"$tmp/out"
  return "$status"
}

row_plugin_url() {
  fresh_cfg
  term "$1" "  $tmp/src/probe.git  "$'\n'"y" plugin add
  [[ $term_status == 0 ]] && gum_asked "Git address of the plugin: " && out_holds "ok added=acme.probe path=$cfg/vgshell/plugins/acme.probe" && installed
}
row_theme_url() {
  fresh_cfg
  term "$1" "$tmp/tsrc/moss.git"$'\n'"n" theme add
  [[ $term_status == 0 ]] \
    && gum_asked "Git address of the theme: " \
    && gum_confirmed "Use the theme moss now?" \
    && out_has "ok added=moss path=$cfg/vgshell/themes/moss" \
    && out_has "   │ vgshell theme apply moss" \
    && ! out_holds "ok theme=moss" \
    && ! theme_file
}
row_theme_apply_yes() {
  fresh_cfg
  term "$1" "$tmp/tsrc/moss.git"$'\n'"y" theme add
  [[ $term_status == 0 ]] \
    && gum_asked "Git address of the theme: " \
    && gum_confirmed "Use the theme moss now?" \
    && out_has "ok added=moss path=$cfg/vgshell/themes/moss" \
    && out_has "   │ vgshell theme apply moss" \
    && out_has "ok theme=moss state=applied shell=applied" \
    && theme_file
}
row_theme_arg_no_offer() {
  fresh_cfg
  run_theme_add_arg "$1" || return 1
  out_has "ok added=moss path=$cfg/vgshell/themes/moss" \
    && [[ ! -e $gum_args.confirm ]] \
    && ! out_holds "│ vgshell theme apply" \
    && ! theme_file
}
row_theme_refused_no_offer() {
  fresh_cfg
  add_moss "$1" || return 1
  term "$1" "$tmp/tsrc/moss.git"$'\n'"y" theme add
  [[ $term_status == 1 ]] \
    && gum_asked "Git address of the theme: " \
    && [[ ! -e $gum_args.confirm ]] \
    && out_has "vgshell: refused: theme=moss reason=exists path=$cfg/vgshell/themes/moss" \
    && ! out_holds "│ vgshell theme apply" \
    && ! theme_file
}
row_empty_url() {
  fresh_cfg
  term "$1" "   " plugin add
  [[ $term_status == 2 ]] && out_has "vgshell: refused: url=missing" && [[ ! -e $cfg/vgshell/plugins ]] || return 1
  term "$1" "" theme add
  [[ $term_status == 2 ]] && out_has "vgshell: refused: url=missing" && [[ ! -e $cfg/vgshell/themes ]]
}
row_cancelled_url() {
  fresh_cfg
  term "$1" cancel plugin add
  [[ $term_status == 1 ]] && out_has "vgshell: refused: cancelled=url"
}
row_gum_missing() {
  fresh_cfg
  INST_BIN="$1" INST_PATH="$bare_path" on_terminal "$tmp/src/probe.git" plugin add
  [[ $term_status == 1 ]] && out_has "vgshell: refused: gum=missing" && ! installed
}
# The add question: what the plugin's landing means, then `add <id>?`.
row_add_no_terminal() {
  fresh_cfg
  INST_BIN="$1" inst "add without a terminal" "$cfg" "$rt_empty" 1 "" "vgshell: refused: no-terminal=acme.probe" plugin add "$tmp/src/probe.git" >/dev/null
  grep -qxF "vgshell: refused: no-terminal=acme.probe" "$tmp/err" && ! installed
}
row_add_declined() {
  fresh_cfg
  term "$1" n plugin add "$tmp/src/probe.git"
  [[ $term_status == 1 ]] && out_holds "Add acme.probe? A plugin can do everything on this computer that you can. [y/N] vgshell: refused: declined=acme.probe" && ! installed
}
row_add_disabled_said() {
  fresh_cfg
  term "$1" y plugin add "$tmp/src/probe.git"
  [[ $term_status == 0 ]] && out_has "vgshell: acme.probe stays off after you install it. Turn it on in the Plugins window when you are ready." \
    && out_holds "Add acme.probe? A plugin can do everything on this computer that you can. [y/N] ok added=acme.probe path=$cfg/vgshell/plugins/acme.probe config=unchanged lands=disabled" && installed
}
row_add_shown_said() {
  fresh_cfg
  term "$1" y plugin add "$tmp/src/widget.git"
  [[ $term_status == 0 ]] && out_has "vgshell: acme.widget turns on as soon as you install it. Its widget appears in the bar." \
    && out_holds "Add acme.widget? A plugin can do everything on this computer that you can. [y/N] ok added=acme.widget path=$cfg/vgshell/plugins/acme.widget config=written lands=shown" && widget_installed
}
row_add_yes() {
  fresh_cfg
  INST_BIN="$1" inst "add --yes" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/probe.git" >/dev/null
  has_line "ok added=acme.probe path=$cfg/vgshell/plugins/acme.probe config=unchanged lands=disabled" && installed
}
row_remove_no_terminal() {
  fresh_cfg; add_probe "$1"
  INST_BIN="$1" inst "remove without a terminal" "$cfg" "$rt_empty" 1 "" "vgshell: refused: no-terminal=acme.probe" plugin remove acme.probe >/dev/null
  grep -qxF "vgshell: refused: no-terminal=acme.probe" "$tmp/err" && installed
}
row_remove_declined() {
  fresh_cfg; add_probe "$1"
  term "$1" n plugin remove acme.probe
  [[ $term_status == 1 ]] && out_holds "Remove acme.probe? VGS deletes the plugin, with every change that you made in its folder. You cannot undo this. Its settings stay. [y/N] vgshell: refused: declined=acme.probe" && installed
}
# Enter alone is a no: the answer a person gives by accident deletes nothing.
row_remove_default() {
  fresh_cfg; add_probe "$1"
  term "$1" "" plugin remove acme.probe
  [[ $term_status == 1 ]] && out_holds "[y/N] vgshell: refused: declined=acme.probe" && installed
}
row_remove_confirmed() {
  fresh_cfg; add_probe "$1"
  term "$1" y plugin remove acme.probe
  [[ $term_status == 0 ]] && out_holds "Remove acme.probe? VGS deletes the plugin, with every change that you made in its folder. You cannot undo this. Its settings stay. [y/N] ok removed=acme.probe" && ! installed
}
row_remove_yes() {
  fresh_cfg; add_probe "$1"
  INST_BIN="$1" inst "remove --yes" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin remove --yes acme.probe >/dev/null
  has_line "ok removed=acme.probe" && ! installed
}

# rows: label | function. Each runs against the vgshell it is handed.
declare -a ROWS=(
  "plugin add without a url asks for one with gum and trims it|row_plugin_url"
  "theme add without a url asks for one with gum and declines apply on no|row_theme_url"
  "theme add applies the new package on an apply yes|row_theme_apply_yes"
  "theme add with a url keeps non-interactive add behaviour|row_theme_arg_no_offer"
  "a refused theme add offers no apply|row_theme_refused_no_offer"
  "an empty url refuses both adds with exit 2 and adds nothing|row_empty_url"
  "a cancelled prompt refuses add as cancelled|row_cancelled_url"
  "add refuses a terminal prompt without gum|row_gum_missing"
  "add without a terminal refuses and installs nothing|row_add_no_terminal"
  "add declined on a terminal installs nothing|row_add_declined"
  "add says a plugin without a bar widget lands turned off|row_add_disabled_said"
  "add says a plugin with a bar widget runs at once and shows in the bar|row_add_shown_said"
  "add --yes installs without a question|row_add_yes"
  "remove without a terminal refuses and keeps the plugin|row_remove_no_terminal"
  "remove declined on a terminal keeps the plugin|row_remove_declined"
  "remove answered with Enter alone keeps the plugin|row_remove_default"
  "remove confirmed on a terminal deletes the plugin|row_remove_confirmed"
  "remove --yes deletes the plugin without a question|row_remove_yes"
)
config_count=0
# run_row FN BIN: whether row FN passes through BIN. The inst calls inside
# a row count their own misses; a row's verdict is its own, so the count
# is left as it was.
run_row() {
  local before="$failures" status=0
  "$1" "$2" || status=$?
  failures="$before"
  return "$status"
}
row_fns=" "
for row in "${ROWS[@]}"; do
  IFS='|' read -r name fn <<<"$row"
  row_fns+="$fn "
  if run_row "$fn" "$tree/bin/vgshell"; then ok "$name"; else fail "$name: exit=${term_status:-} out=[$(tr -d '\r' <"$tmp/out" | tail -n 3)]"; fi
done

# Usage: a second argument is refused before any question.
cfg="$tmp/cfg-usage"
tinst "plugin add refuses a second argument" "$cfg" "$rt_empty" 2 "" "vgshell: refused: argument=x" plugin add "$tmp/src/probe.git" x
tinst "plugin remove refuses a second argument" "$cfg" "$rt_empty" 2 "" "vgshell: refused: argument=x" plugin remove acme.probe x
tinst "plugin add without a url or a terminal is exit 2" "$cfg" "$rt_empty" 2 "" "vgshell: refused: url=missing" plugin add

# controls: label, the text in bin/vgshell and its replacement, and the
# function of the row the rule serves, one control per four entries.
declare -a CONTROLS=(
  "plugin add asks for a missing url" '        if [[ -z $url ]]; then url="$(ask_url plugin)" || exit $?; fi' '' row_plugin_url
  "theme add asks for a missing url" '        if [[ -z $arg && $sub == add ]]; then arg="$(ask_url theme)" || exit $?; prompted=1; fi' '' row_theme_url
  "prompted theme add offers the apply" '        if [[ $sub == add && $prompted == 1 ]]; then offer_theme_apply "$theme_added"; fi' '' row_theme_url
  "theme add with a url stays non-interactive" '        if [[ $sub == add && $prompted == 1 ]]; then offer_theme_apply "$theme_added"; fi' '        if [[ $sub == add ]]; then offer_theme_apply "$theme_added"; fi' row_theme_arg_no_offer
  "the apply offer runs apply on yes" '  "$self" theme apply "$name"' '  :' row_theme_apply_yes
  "the apply offer skips apply on no" '    1 | 130) return 0 ;;' '    1 | 130) ;;' row_theme_url
  "a refused theme add offers nothing" '  node "$theme_judge" display "$format" add <<<"$result" || exit $?' '  [[ $status == 0 ]] || offer_theme_apply moss; node "$theme_judge" display "$format" add <<<"$result" || exit $?' row_theme_refused_no_offer
  "the url loses its leading blanks" 'url="${url#"${url%%[![:space:]]*}"}"' ':' row_plugin_url
  "the url loses its trailing blanks" 'url="${url%"${url##*[![:space:]]}"}"' ':' row_plugin_url
  "an empty url refuses" '  [[ -n $url ]] || refuse 2 "url=missing"' '  [[ -n $url ]] || true' row_empty_url
  "a cancelled prompt is its own refusal" '    130) refuse 1 "cancelled=url" "Canceled. Nothing was added." ;;' '' row_cancelled_url
  "the prompt needs gum" '  command -v gum >/dev/null || refuse 1 "gum=missing"' '  true || refuse 1 "gum=missing"' row_gum_missing
  "remove asks before it deletes" '  confirm_change remove "$id" "Remove $id? VGS deletes the plugin, with every change that you made in its folder. You cannot undo this. Its settings stay." "VGS keeps the plugin installed. Open Remove again when you are ready."' '' row_remove_declined
  "remove takes --yes" '$sub == update || $sub == remove) && ${1:-} == --yes' '$sub == update) && ${1:-} == --yes' row_remove_yes
  "add takes --yes" '($sub == add || $sub == update' '($sub == update' row_add_yes
  "add asks before it installs" '  confirm_change add "$id" "Add $id? A plugin can do everything on this computer that you can." "VGS leaves the plugin uninstalled. Open Add again when you are ready."' '' row_add_declined
  "add says a widget plugin shows in the bar" 'turns on as soon as you install it. Its widget appears in the bar.' 'is installed.' row_add_shown_said
  "add says a plugin without a widget lands turned off" 'stays off after you install it. Turn it on in the Plugins window when you are ready.' 'is installed.' row_add_disabled_said
)
for ((i = 0; i < ${#CONTROLS[@]}; i += 4)); do
  label="${CONTROLS[i]}" fn="${CONTROLS[i + 3]}"
  [[ $row_fns == *" $fn "* ]] || { echo "test-vgshell-prompts: control=$((i / 4)) row=unknown value=[$fn]" >&2; exit 1; }
  tree_control "prompt-$((i / 4))" bin/vgshell "${CONTROLS[i + 1]}" "${CONTROLS[i + 2]}"
  if run_row "$fn" "$THEME_BIN"; then fail "control: $label: $fn passes without the rule"; else ok "control: $fn fails without the rule: $label"; fi
  if [[ $fn == row_theme_refused_no_offer ]]; then
    check "the refused add control preserves the refusal status" test "$term_status" == 1
    check "the refused add control reaches the apply question" gum_confirmed "Use the theme moss now?"
    check "the refused add control applies the package after yes" theme_file
  fi
  unset THEME_BIN
done

rows_done test-vgshell-prompts
