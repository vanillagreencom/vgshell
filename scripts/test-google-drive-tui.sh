#!/usr/bin/env bash
# The vgs.google-drive floating TUIs, shell/plugins/vgs.google-drive/tui/,
# against a stand-in runner that logs its argv and a stand-in gum that
# answers each question from a list. It proves that Set up hourly sync runs
# the runner's install; that Sign in to Google runs its authorize and turns
# this run's refusal, never an earlier run's, into a plain sentence; that
# Add a folder pair hands the runner the answers as one JSON definition, a
# quote and a backslash in a name included, turns a refused rule into a
# sentence, and says plainly when the runner added the pair but could not
# install the hourly sync; that Remove a folder pair removes the pair its
# id names after a yes, refuses an id the runner does not list, and
# refuses no id, an id over 256 characters and an id with a control
# character before any runner call; that Start the folder pair list again runs the
# runner's repair after a yes and turns this run's valid-list refusal into
# a plain sentence; that Sign out runs the runner's sign-out for its own
# direction only after a yes and turns this run's refusal into a plain
# sentence; and that each script refuses an extra argument. Each run has a
# terminal of its own from script(1), since the library asks only on a
# terminal, an empty environment but for the names the presenter hands a
# script, and a PATH of the stand-ins and a few host tools, so no run
# reaches the user's keyring, systemd or Google Drive.
#
# The controls at the end edit a copy of a script, one rule at a time, and
# require its case to fail on the copy.
# Allow once forwards a pair and digest. Its private prompt requires an
# answer on the visible terminal, even if the caller set unattended mode.
# Initialization's selector hands only a listed pair id to the runner;
# the runner test owns comparison and consent, not this stand-in.
set -euo pipefail

self="$(readlink -f -- "${BASH_SOURCE[0]}")"
repo="$(cd -- "$(dirname -- "$self")/.." && pwd)"
plugin_src="$repo/shell/plugins/vgs.google-drive"
TMP_ROOT="$(mktemp -d)" || { echo "test-google-drive-tui: scratch=mktemp-failed" >&2; exit 1; }
[[ -d $TMP_ROOT && ! -L $TMP_ROOT ]] || { echo "test-google-drive-tui: scratch=not-a-directory value=[$TMP_ROOT]" >&2; exit 1; }
TMP_ROOT="$(cd -- "$TMP_ROOT" && pwd -P)" || { echo "test-google-drive-tui: scratch=resolve-failed" >&2; exit 1; }
trap 'rm -rf -- "${TMP_ROOT:?}"' EXIT
for tool in script python3 stat tail grep dirname mkdir cat stty; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    printf 'test-google-drive-tui: status=not-measured missing=%s\n' "$tool"
    exit 77
  fi
done

failures=0
ok() { printf '  ok    %s\n' "$*"; }
fail() { failures=$((failures + 1)); printf '  FAIL  %s\n' "$*"; }

tools="$TMP_ROOT/tools"
plugin="$TMP_ROOT/plugin"
home="$TMP_ROOT/home"
log="$home/.local/state/vgshell/google-drive/setup.log"
mkdir -p "$tools" "$plugin/bin" "$plugin/tui" "$home" "$TMP_ROOT/run"
for tool in bash sh script stat tail grep dirname mkdir cat stty; do ln -s -- "$(command -v "$tool")" "$tools/$tool"; done
# gum: `input` and `choose` print the next answer, `confirm` answers yes
# for `yes`; every other use, the header's box, prints its words.
cat >"$tools/gum" <<SH
#!$(command -v bash)
next() {
  local n=0
  [[ -f "$TMP_ROOT/answered" ]] && n=\$(<"$TMP_ROOT/answered")
  mapfile -t answers <"$TMP_ROOT/answers"
  printf '%s' "\$((n + 1))" >"$TMP_ROOT/answered"
  printf '%s' "\${answers[n]-}"
}
case "\$1" in
  input | choose) next; printf '\n' ;;
  confirm) printf 'CONFIRM_PROMPT_STDERR\n' >&2; printf '%s\n' "\$@" >"$TMP_ROOT/prompt"; [[ \$(next) == yes ]] ;;
  *) printf '%s\n' "\$*" ;;
esac
SH
# The runner: logs its argv as one JSON line, then answers from the mode
# file, `fail <line>` for a refusal with that line and no other, and
# `fail-after-list <line>` for a refusal after the pair list, and
# `install-failed` for a pair-add that kept the pair but could not install
# the units.
cat >"$plugin/bin/google-drive" <<SH
#!$(command -v bash)
$(command -v python3) -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$TMP_ROOT/calls"
mode=""
[[ -f "$TMP_ROOT/mode" ]] && mode="\$(<"$TMP_ROOT/mode")"
if [[ \$mode == fail-after-list* && \$1 != pairs ]]; then
  printf 'PRIVATE_OUTPUT\n'
  printf '%s\n' "\${mode#fail-after-list }" >&2
  exit 1
fi
if [[ \$mode == fail* && \$mode != fail-after-list* ]]; then
  [[ -n \${mode#fail} ]] && printf '%s\n' "\${mode#fail }" >&2
  exit 1
fi
case "\$1" in
  install) echo "installed=vgs-google-drive.timer changed=2" ;;
  authorize) echo "authorized=\$2" ;;
  pairs) printf 'docs\tDocuments\ninbox\tAgent uploads\n' ;;
  pairs-reset) echo "reset=pairs.json.damaged-20261011T091349Z" ;;
  pair-add)
    echo "added=x"
    [[ \$mode != install-failed ]] || echo "install=failed systemctl=missing"
    [[ \$mode != install-reload ]] || echo "install=failed systemctl=failed args=daemon-reload exit=1" ;;
  pair-remove) echo "removed=\$2" ;;
  sign-out) echo "signed-out=\$2" ;;
  allow-once)
    echo "Google Drive  report.txt"
    VGS_TUI_UNATTENDED=1 "\$BASH" "\$VGS_PLUGIN_DIR/tui/allow-once.sh" --confirm 3000 2 || { [[ \$? == 1 ]] && echo canceled; exit; }
    echo "allowed=\$3" ;;
  initialize)
    if [[ \$mode == initialize-confirm ]]; then
      "\$BASH" "\$VGS_PLUGIN_DIR/tui/initialize-confirm.sh" || exit \$?
    fi
    if [[ \$mode == initialize-fail ]]; then
      echo 'Rename or remove the duplicate names in Drive before trying again: vgsdrive:Docs/reports/photo.jpg.'
      echo 'google-drive: refused: initialize=listing-ambiguous path="vgsdrive:Docs/reports/photo.jpg"' >&2
      exit 1
    fi
    echo "initialized=\$3" ;;
esac
SH
chmod 755 "$tools/gum" "$plugin/bin/google-drive"

# tui SCRIPT MODE ANSWERS [ARGS...]: runs SCRIPT, a file under the plugin
# copy's tui/, with the runner in MODE and gum answering ANSWERS, one a
# line; the exit status in $status, the screen in $screen, the runner's
# calls as one JSON list in $calls.
tui() {
  local file="$1" mode="$2" answers="$3" command
  shift 3
  printf '%s' "$mode" >"$TMP_ROOT/mode"
  printf '%s\n' "$answers" >"$TMP_ROOT/answers"
  rm -f -- "$TMP_ROOT/answered" "$TMP_ROOT/calls"
  : >"$TMP_ROOT/calls"
  command="$(printf '%q ' bash "$file" "$@")"
  status=0
  # script(1) runs the command with $SHELL, else the login shell, which
  # need not read bash's quoting.
  env -i PATH="$tools" HOME="$home" VGS_TEST_RUN=1 TMPDIR="$TMP_ROOT" XDG_CONFIG_HOME="$home/.config" \
    XDG_CACHE_HOME="$home/.cache" XDG_DATA_HOME="$home/.local/share" XDG_STATE_HOME="$home/.local/state" \
    XDG_RUNTIME_DIR="$TMP_ROOT/run" SHELL="$tools/bash" TERM=dumb VGS_TUI_LIB="$repo/bin/lib/tui.sh" VGS_PLUGIN_ID=vgs.google-drive VGS_PLUGIN_DIR="$plugin" \
    script -qec "$command" /dev/null </dev/null >"$TMP_ROOT/screen" 2>&1 || status=$?
  if ! screen="$(tr -d '\r' <"$TMP_ROOT/screen")"; then fail "${file##*/}: the screen capture is unreadable"; exit 1; fi
  calls="$(python3 -c 'import json,sys; print(json.dumps([json.loads(l) for l in open(sys.argv[1]) if l.strip()]))' "$TMP_ROOT/calls")"
}
shows() { [[ $screen == *"$1"* ]]; }
# The one pair-add call's definition as sorted JSON, else what it was.
defined() { python3 -c '
import json, sys
c = json.loads(sys.argv[1])
if len(c) != 1 or c[0][:2] != ["pair-add", "--definition"]:
    print("calls=" + sys.argv[1]); sys.exit()
try:
    print(json.dumps(json.loads(c[0][2]), sort_keys=True))
except ValueError:
    print("not-json " + c[0][2])' "$calls"; }

copy_scripts() { cp -- "$plugin_src"/tui/*.sh "$plugin/tui/"; }

# The cases, each a check on its runs: they return 1 on a miss. Each takes
# the plugin copy's script it runs, which a control replaces.
case_setup_installs() {
  tui "$1" "" ""
  [[ $status == 0 && $calls == '[["install"]]' ]] && shows "Google Drive syncs every hour while you are logged in."
}
case_setup_failure_reads_plainly() {
  tui "$1" "fail google-drive: refused: systemctl=failed args=daemon-reload exit=1" ""
  [[ $status == 1 ]] && shows "could not reload" && shows "Set up again" && ! shows "systemctl=failed" && grep -q -F "systemctl=failed" -- "$log" || return 1
  tui "$1" "fail google-drive: refused: systemctl=failed args=enable,--now,vgs-google-drive.timer exit=1" ""
  [[ $status == 1 ]] && shows "could not turn on" && shows "Set up again" && ! shows "timer" || return 1
  tui "$1" "fail google-drive: refused: runtime-dir=unset" ""
  [[ $status == 1 ]] && shows "session folder is missing" && shows "Sign out of this computer" && ! shows "runtime-dir=" || return 1
  tui "$1" "fail PRIVATE_DIAGNOSTIC" ""
  [[ $status == 1 ]] && shows "cause is unknown" && shows "disk space" && ! shows "PRIVATE_DIAGNOSTIC"
}
case_connect_runs_its_direction() {
  tui "$plugin/tui/connect.sh" "" ""
  [[ $status == 0 && $calls == '[["authorize"]]' ]]
}
case_connect_reads_this_runs_refusal() {
  tui "$1" "fail google-drive: refused: credential=absent account=client-secret" ""
  [[ $status == 1 ]] && shows "client secret is missing" && shows "Google Drive page" || return 1
  tui "$1" "fail" ""
  [[ $status == 1 && ! -s $log ]] && shows "cause is unknown" && shows "Google account" && ! shows "client secret"
}
case_add_pair_defines_the_answers() {
  tui "$1" "" "$(printf '%s\n' 'My "Docs" \ 2026' '/Docs/Taxes/' "$home/gdrive/")"
  [[ $status == 0 ]] || return 1
  [[ $(defined) == "$(python3 -c 'import json,sys; print(json.dumps({"id": "my-docs-2026", "label": "My \"Docs\" \\ 2026", "remote": "Docs/Taxes", "local": sys.argv[1] + "/gdrive"}, sort_keys=True))' "$home")" ]]
}
case_add_pair_refusal_reads_plainly() {
  tui "$1" "fail google-drive: refused: pair=docs rule=local-overlap" "$(printf '%s\n' Docs Inbox "$home/inbox")"
  [[ $status == 1 ]] && shows "This folder overlaps a folder of another folder pair." && ! shows "rule=local-overlap" || return 1
  tui "$1" "fail google-drive: refused: pair=docs rule=drive-shortcut" "$(printf '%s\n' Docs Inbox "$home/inbox")"
  [[ $status == 1 ]] && shows "This folder belongs to another person" && ! shows "rule=drive-shortcut"
}
case_add_pair_pairs_invalid_refusal_reads_plainly() {
  tui "$1" "fail google-drive: refused: pairs=invalid pair=docs rule=local-overlap" "$(printf '%s\n' Docs Inbox "$home/inbox")"
  [[ $status == 1 && $(defined) != calls=* ]] && shows "Start the folder pair list again" && ! shows "pairs=invalid" && ! shows "rule=local-overlap"
}
case_add_pair_install_failure_reads_plainly() {
  tui "$1" "install-failed" "$(printf '%s\n' Docs Docs "$home/docs")"
  [[ $status == 1 && $(defined) != calls=* ]] && shows "VGS added Docs." && shows "Set up again" && ! shows "install=failed" &&
    grep -q -x -F "install=failed systemctl=missing" -- "$log" || return 1
  tui "$1" "install-reload" "$(printf '%s\n' Docs Docs "$home/docs")"
  [[ $status == 1 ]] && shows "VGS added Docs." && shows "could not reload" && shows "Set up again" && ! shows "systemctl=" || return 1
  tui "$1" "" "$(printf '%s\n' Docs Docs "$home/docs")"
  [[ $status == 0 ]] && ! shows "VGS could not set up the hourly sync."
}
case_remove_pair_removes_the_named_after_yes() {
  tui "$1" "" yes docs
  [[ $status == 0 && $calls == '[["pairs", "--lines"], ["pair-remove", "docs"]]' ]] && shows "Documents" || return 1
  tui "$1" "" no docs
  [[ $status == 0 && $calls == '[["pairs", "--lines"]]' ]] || return 1
  tui "$1" "" yes nope
  [[ $status == 1 && $calls == '[["pairs", "--lines"]]' ]] && grep -q -x -F "google-drive: refused: pair=unknown id=nope" -- "$log"
}
case_remove_pair_refuses_a_bad_id() {
  local long
  printf -v long '%257s' ''
  tui "$1" "" yes
  [[ $status == 2 && $calls == '[]' ]] || return 1
  tui "$1" "" yes "${long// /a}"
  [[ $status == 2 && $calls == '[]' ]] || return 1
  tui "$1" "" yes "${long:0:256}"
  [[ $status == 1 && $calls == '[["pairs", "--lines"]]' ]] || return 1
  tui "$1" "" yes $'docs\tx'
  [[ $status == 2 && $calls == '[]' ]]
}
case_reset_pairs_runs_after_yes() {
  tui "$1" "" yes
  [[ $status == 0 && $calls == '[["pairs-reset"]]' ]] && grep -q -x -F "reset=pairs.json.damaged-20261011T091349Z" -- "$log" || return 1
  tui "$1" "" no
  [[ $status == 0 && $calls == '[]' ]]
}
case_reset_pairs_reads_this_runs_refusal() {
  tui "$1" "fail google-drive: refused: pairs=valid" yes
  [[ $status == 0 ]] && ! shows "pairs=valid" || return 1
  tui "$1" "fail" yes
  [[ $status == 1 && ! -s $log ]] && shows "cause is unknown" && shows "Check the list" && shows "moved the old list" && ! shows "pairs=valid"
}
case_sign_out_runs_its_direction_after_yes() {
  tui "$plugin/tui/sign-out.sh" "" yes
  [[ $status == 0 && $calls == '[["sign-out"]]' ]] || return 1
  tui "$plugin/tui/sign-out.sh" "" no
  [[ $status == 0 && $calls == '[]' ]]
}
case_sign_out_reads_this_runs_refusal() {
  tui "$1" "fail google-drive: refused: credential=locked account=token" yes
  [[ $status == 1 ]] && shows "Your keyring is locked." && shows "Unlock the keyring" && ! shows "credential=locked" || return 1
  tui "$1" "fail" yes
  [[ $status == 1 ]] && shows "cause is unknown" && shows "may still sync" && ! shows "keyring is locked"
}
case_initialize_routes_the_selected_pair() {
  tui "$1" "" "" docs
  [[ $status == 0 && $calls == '[["pairs", "--lines"], ["initialize", "--pair", "docs"]]' ]] || return 1
  tui "$1" "" "Agent uploads (inbox)"
  [[ $status == 0 && $calls == '[["pairs", "--lines"], ["initialize", "--pair", "inbox"]]' ]] || return 1
  tui "$1" "" "" nope
  [[ $status == 1 && $calls == '[["pairs", "--lines"]]' ]]
}
case_initialize_keeps_the_runners_explanation() {
  tui "$1" initialize-fail "" docs
  [[ $status == 1 && $calls == '[["pairs", "--lines"], ["initialize", "--pair", "docs"]]' ]] &&
    shows 'Rename or remove the duplicate names in Drive before trying again: vgsdrive:Docs/reports/photo.jpg.' &&
    ! shows 'initialize=listing-ambiguous' && grep -q -F 'initialize=listing-ambiguous' -- "$log"
}
# The wrapper logs diagnostics, while the real private confirmation child
# must still give gum a visible terminal for its stderr prompt.
case_initialize_confirmation_is_visible() {
  tui "$plugin/tui/initialize.sh" initialize-confirm yes docs
  [[ $status == 0 && $calls == '[["pairs", "--lines"], ["initialize", "--pair", "docs"]]' ]] && shows CONFIRM_PROMPT_STDERR
}
# The screen is the result of the terminal task. Check the consequence and
# next action, and that no diagnostic or private value reaches the screen.
case_connect_keyring_failure() {
  tui "$1" "fail google-drive: refused: credential=secret-tool-timeout account=client-id" ""
  [[ $status == 1 ]] && shows "keyring did not answer" && shows "try again" && ! shows "credential=" || return 1
  tui "$1" "fail google-drive: refused: credential=secret-tool-failed account=client-secret" ""
  [[ $status == 1 ]] && shows "could not read" && shows "keyring" && ! shows "credential=" || return 1
  tui "$1" "fail google-drive: refused: store=failed account=token" ""
  [[ $status == 1 ]] && shows "signed out" && shows "Sign in again" && ! shows "account=token" || return 1
  tui "$1" "fail google-drive: refused: authorize=failed exit=1" ""
  [[ $status == 1 ]] && shows "sign-in program stopped" && shows "try again" && ! shows "authorize="
}
case_pair_list_unreadable() {
  tui "$1" "fail google-drive: refused: pairs=invalid pairs-file=unreadable-EACCES" yes docs
  [[ $status == 1 && $calls == '[["pairs", "--lines"]]' ]] && shows "Check access" && ! shows "unreadable-EACCES" || return 1
  tui "$1" "fail google-drive: refused: pairs=invalid pairs-file=not-json" yes docs
  [[ $status == 1 && $calls == '[["pairs", "--lines"]]' ]] && shows "Start the list again" && ! shows "pairs-file="
}
case_remove_unconfirmed() {
  tui "$1" "fail-after-list google-drive: refused: pair=unknown" yes docs
  [[ $status == 1 ]] && shows "no longer exists" && shows "current list" && ! shows "PRIVATE_OUTPUT" || return 1
  tui "$1" "fail-after-list PRIVATE_DIAGNOSTIC" yes docs
  [[ $status == 1 ]] && shows "may have been removed" && shows "Check the list" && shows "stops syncing" && ! shows "PRIVATE_" &&
    grep -q -F "PRIVATE_DIAGNOSTIC" -- "$log"
}
case_reset_conflict() {
  tui "$1" "fail google-drive: refused: kept=exists" yes
  [[ $status == 1 ]] && shows "already exists" && shows "try again" && ! shows "kept=exists"
}
case_sign_out_unconfirmed() {
  tui "$1" "fail google-drive: refused: sign-out=incomplete presence=present account=token" yes
  [[ $status == 1 ]] && shows "still in the keyring" && shows "may still sync" && ! shows "presence=" || return 1
  tui "$1" "fail google-drive: refused: sign-out=incomplete presence=unavailable account=token" yes
  [[ $status == 1 ]] && shows "could not check" && shows "Check the sign-in" && ! shows "presence=" || return 1
  tui "$1" "fail google-drive: refused: clear=failed exit=1 account=token" yes
  [[ $status == 1 ]] && shows "could not clear" && shows "may still sync" && ! shows "account=token"
}
case_allow_once() {
  local digest
  printf -v digest '%064d' 0
  tui "$1" "" yes docs "$digest"
  [[ $status == 0 && $calls == "[[\"allow-once\", \"--pair\", \"docs\", \"--digest\", \"$digest\"]]" ]] &&
    shows "Google Drive  report.txt" && shows CONFIRM_PROMPT_STDERR && grep -qxF -- '--default=false' "$TMP_ROOT/prompt" || return 1
  grep -qF -- '3000 files from Google Drive and 2 files from this computer' "$TMP_ROOT/prompt" || return 1
  tui "$1" "" no --confirm 412 0
  [[ $status == 1 && $calls == '[]' ]] && grep -qF -- 'Remove 412 files from Google Drive and sync this pair once?' "$TMP_ROOT/prompt" || return 1
  tui "$1" "" no --confirm 0 1
  [[ $status == 1 && $calls == '[]' ]] && grep -qF -- 'Remove 1 file from this computer and sync this pair once?' "$TMP_ROOT/prompt" || return 1
  tui "$1" "" no docs "$digest"
  [[ $status == 0 ]] && shows CONFIRM_PROMPT_STDERR && shows canceled && ! shows allowed= || return 1
  tui "$1" "fail google-drive: refused: allow=changed" yes docs "$digest"
  [[ $status == 1 ]] && shows "The list changed" && ! shows "allow=changed" || return 1
  tui "$1" "" yes docs invalid
  [[ $status == 2 && $calls == '[]' ]]
}
case_refuses_an_argument() {
  local script
  mkdir -p -- "${log%/*}"
  for script in setup add-pair connect sign-out reset-pairs remove-pair initialize; do
    printf 'previous run\n' >"$log"
    tui "$plugin/tui/$script.sh" "" "" extra extra
    [[ $status == 2 && $calls == '[]' && $(wc -l <"$log") == 1 ]] || return 1
  done
}
CASES=(case_setup_installs:setup case_setup_failure_reads_plainly:setup case_connect_runs_its_direction:connect case_connect_reads_this_runs_refusal:connect
  case_add_pair_defines_the_answers:add-pair case_add_pair_refusal_reads_plainly:add-pair case_add_pair_pairs_invalid_refusal_reads_plainly:add-pair case_add_pair_install_failure_reads_plainly:add-pair
  case_remove_pair_removes_the_named_after_yes:remove-pair case_remove_pair_refuses_a_bad_id:remove-pair case_reset_pairs_runs_after_yes:reset-pairs case_reset_pairs_reads_this_runs_refusal:reset-pairs
  case_sign_out_runs_its_direction_after_yes:sign-out case_sign_out_reads_this_runs_refusal:sign-out
  case_initialize_routes_the_selected_pair:initialize
  case_initialize_keeps_the_runners_explanation:initialize
  case_initialize_confirmation_is_visible:initialize-confirm
  case_connect_keyring_failure:connect case_pair_list_unreadable:initialize case_pair_list_unreadable:remove-pair
  case_remove_unconfirmed:remove-pair case_reset_conflict:reset-pairs case_sign_out_unconfirmed:sign-out
  case_allow_once:allow-once case_refuses_an_argument:setup)
copy_scripts
for entry in "${CASES[@]}"; do
  case="${entry%%:*}"
  if "$case" "$plugin/tui/${entry#*:}.sh"; then ok "${case#case_}"; else fail "${case#case_}: status=$status calls=$calls screen=[${screen//$'\n'/ | }]"; fi
done

# Controls: a case, its script, the text in that script it needs, and a
# replacement without the rule.
CONTROL_CASES=(case_setup_installs case_connect_reads_this_runs_refusal case_add_pair_defines_the_answers case_add_pair_refusal_reads_plainly case_add_pair_pairs_invalid_refusal_reads_plainly case_add_pair_install_failure_reads_plainly
  case_remove_pair_removes_the_named_after_yes case_remove_pair_removes_the_named_after_yes case_remove_pair_refuses_a_bad_id case_remove_pair_refuses_a_bad_id case_reset_pairs_runs_after_yes case_reset_pairs_reads_this_runs_refusal case_sign_out_runs_its_direction_after_yes case_sign_out_reads_this_runs_refusal)
CONTROL_SCRIPTS=(setup connect add-pair add-pair add-pair add-pair remove-pair remove-pair remove-pair remove-pair reset-pairs reset-pairs sign-out sign-out)
CONTROL_NEEDLES=('"$runner" install >>"$log"' ': >"$log"' 's="${s//\"/\\\"}";' '*rule=local-overlap* | *rule=remote-overlap*)' '*pairs=invalid*)' "*\$'\\n'install=failed*"
  'vgs_tui_confirm "Remove this folder pair? Its files stay." || status=$?' '[[ $listed != "$id" ]] || label="$name"' '${#1} -le 256' '$1 != *[[:cntrl:]]*' '"$runner" pairs-reset' ': >"$log"' 'vgs_tui_confirm "Sign out of Google Drive?" || status=$?' '"credential=locked account=token")')
CONTROL_REPLACEMENTS=('true >>"$log"' ':' ':;' '*rule=no-such-rule*)' '*pairs=no-such*)' '*no-such*' 'true' 'label="$name"' '${#1} -le 999' 'true' 'true' ':' 'true' '"credential=no-such account=token")')
CONTROL_CASES+=(case_initialize_routes_the_selected_pair)
CONTROL_SCRIPTS+=(initialize)
CONTROL_NEEDLES+=('"$runner" initialize --pair "$selected"')
CONTROL_REPLACEMENTS+=('"$runner" status --pair "$selected"')
CONTROL_CASES+=(case_initialize_keeps_the_runners_explanation)
CONTROL_SCRIPTS+=(initialize)
CONTROL_NEEDLES+=('"$runner" initialize --pair "$selected" 2>>"$log"')
CONTROL_REPLACEMENTS+=('"$runner" initialize --pair "$selected"')
CONTROL_CASES+=(case_initialize_confirmation_is_visible)
CONTROL_SCRIPTS+=(initialize-confirm)
CONTROL_NEEDLES+=('if [[ -t 1 ]]; then exec 2>&1; fi')
CONTROL_REPLACEMENTS+=(':')
CONTROL_CASES+=(case_setup_failure_reads_plainly case_connect_keyring_failure case_pair_list_unreadable case_pair_list_unreadable
  case_remove_unconfirmed case_reset_conflict case_sign_out_unconfirmed)
CONTROL_SCRIPTS+=(setup connect initialize remove-pair remove-pair reset-pairs sign-out)
CONTROL_NEEDLES+=('"systemctl=failed args=daemon-reload "*)' '"store=failed account=token")'
  '"pairs=invalid pairs-file=unreadable-"*)' '"pairs=invalid pairs-file=unreadable-"*) sentence="VGS could not read the folder pair list.'
  '"$runner" pair-remove "$id" >>"$log"' '"google-drive: refused: kept=exists")'
  '"sign-out=incomplete presence=unavailable account=token")')
CONTROL_REPLACEMENTS+=('no-such)' 'no-such)' 'no-such)' 'no-such)' '"$runner" pair-remove "$id"' 'no-such)' 'no-such)')
CONTROL_CASES+=(case_allow_once case_allow_once)
CONTROL_SCRIPTS+=(allow-once allow-once)
CONTROL_NEEDLES+=('unset VGS_TUI_UNATTENDED' '--default=false')
CONTROL_REPLACEMENTS+=(':' '--default=true')
for i in "${!CONTROL_CASES[@]}"; do
  case="${CONTROL_CASES[i]}"
  script="$plugin/tui/${CONTROL_SCRIPTS[i]}.sh"
  copy_scripts
  if ! python3 - "$script" "${CONTROL_NEEDLES[i]}" "${CONTROL_REPLACEMENTS[i]}" <<'PY2'
import sys
path, needle, replacement = sys.argv[1:]
source = open(path).read()
if source.count(needle) != 1:
    sys.exit("control text occurs %d times: %s" % (source.count(needle), needle))
open(path, "w").write(source.replace(needle, replacement))
PY2
  then
    fail "control $case: its text must occur once"
  elif "$case" "$script"; then
    fail "control $case: passed on a copy without the rule"
  else
    ok "control $case"
  fi
done

if [[ $failures -gt 0 ]]; then
  printf 'test-google-drive-tui: failures=%d\n' "$failures"
  exit 1
fi
printf 'test-google-drive-tui: ok cases=%d controls=%d\n' "${#CASES[@]}" "${#CONTROL_CASES[@]}"
