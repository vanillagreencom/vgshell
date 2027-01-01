#!/usr/bin/env bash
# Controls for bin/vgshell-tui, the floating TUI presenter, and `vgshell tui
# present`, which hands it a command. present runs on a pseudo-terminal
# script(1) opens, with a key typed every 0.2 s, and runs stub commands: the
# Done and Failed prompts, the skip on 130, a typed Ctrl-C, the exit code,
# the logo, every line of bin/lib/logo.txt at the content edge, the plain
# presentation, the gum.env parse, the argv list, the exported paths and
# the plugin copy, and the exit record: its running and ended files, the
# key's lock, a busy key, a termination and reap, and the failure marker
# through which a later run of a plugin closes that plugin's older failed
# window. launch and `vgshell tui
# present` run against a stub
# xdg-terminal-exec that records its argv, behind a stub setsid that
# records its first argument and runs the rest in the foreground. `vgshell tui
# list` and `vgshell tui open` run against a stub qs that answers the shell's
# reply and records its arguments. The ssh verbs run against the same
# stub terminal, a stub tmux and a stub ssh: the launcher's argv, the tmux
# plan for no tmux, no tailnet session, attached and unattached clients,
# session-local status-right, a hostile
# device name, and the prompt that keeps a failure on screen. No row opens
# a terminal window or reaches a tmux server or ssh.
# loads: shell/plugins/vgs.tailscale/bin/second-network -- the presenter invokes the second terminal helper
set -euo pipefail

source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/vgshell-rows.sh"
command -v script >/dev/null || { echo "test-vgshell-tui: status=not-measured missing=script"; exit 77; }
command -v timeout >/dev/null || { echo "test-vgshell-tui: status=not-measured missing=timeout"; exit 77; }
subject="$repo/bin/vgshell-tui"
# The record directory contains a run ID too, so changing the next run's
# ID must leave this path unchanged.
stubs="$tmp/stubs"; state="$tmp/state"; rt="$tmp/rt-1-1"; snap="$tmp/snapshot"
gum_env="$state/vgshell/theme/gum.env"
mkdir -p "$stubs" "$state/vgshell/theme" "$rt"
tui_env=("${base_env[@]}" PATH="$stubs:$base_path" SHELL="$BASH" XDG_STATE_HOME="$state" XDG_RUNTIME_DIR="$rt")

stub() { printf '#!/bin/sh\n%s\n' "$2" >"$stubs/$1"; chmod +x "$stubs/$1"; } # NAME BODY
stub exits 'echo "ran $1"; exit "$1"'
stub record ": >\"$tmp/argv\"; for a; do printf '%s\\n' \"\$a\" >>\"$tmp/argv\"; done"
stub envdump 'printf "LIB=%s\nLOGO=%s\nID=%s\nDIR=%s\nACCENT=%s\nCONFIRM=%s\n" "${VGS_TUI_LIB-unset}" "${VGS_TUI_LOGO-unset}" "${VGS_PLUGIN_ID-unset}" "${VGS_PLUGIN_DIR-unset}" "${VGS_TUI_ACCENT-unset}" "${GUM_CONFIRM_SELECTED_BACKGROUND-unset}"'
stub setsid "printf '%s\\n' \"\$1\" >\"$tmp/setsid\"; case \"\$1\" in -f|-w) shift ;; esac; exec \"\$@\""
# waitint SECS records its pid, then sleeps as that pid until SECS pass or a
# signal ends it.
stub waitint "echo \$\$ >\"$tmp/child\"; exec sleep \"\$1\""
stub xdg-terminal-exec "printf 'launch\\n' >>\"$tmp/term-launches\"; : >\"$tmp/term\"; for a; do printf '%s\\n' \"\$a\" >>\"$tmp/term\"; done; printf '%s\\n' \"\${VGSHELL_RUNNER_PID-unset}\" >\"$tmp/term-env\""

# on_tty BIN ARGS...: BIN on a pseudo-terminal; stdout and stderr together
# land in $tmp/out, the exit status in $tty_status. A key is typed every
# 0.2 s: present drops keys queued within 0.1 s of each other as terminal
# replies, so the gap lets the next key answer the prompt. timeout ends a
# run whose prompt never gets its key.
on_tty() {
  local cmd
  cmd="$(printf '%q ' "$@")"
  set +e
  { while printf x; do sleep 0.2; done; } |
    timeout 30 "${tui_env[@]}" script -qec "$cmd" /dev/null >"$tmp/out" 2>&1
  tty_status=${PIPESTATUS[1]}
  set -e
}
# A supervisor can ignore SIGPIPE before Bash starts. Exercise the actual
# helper with a reader that exits at once; its old loop must hit the bound.
{
  declare -p tmp tui_env
  declare -f on_tty
  printf '%s\n' 'on_tty true' 'exit "$tty_status"'
} >"$tmp/typist.sh"
python3 - "$tmp/typist.sh" "$tmp/typist-old.sh" <<'PY'
import pathlib, sys
source = pathlib.Path(sys.argv[1]).read_text()
needle = 'while printf x; do'
assert source.count(needle) == 1
mutant = source.replace(needle, 'while :; do printf x;')
assert mutant != source
pathlib.Path(sys.argv[2]).write_text(mutant)
PY
for row in 'typist|0' 'typist-old|124'; do
  IFS='|' read -r helper want_status <<<"$row"
  helper_status=0
  (trap '' PIPE; timeout --kill-after=1 5 "${base_env[@]}" "$BASH" "$tmp/$helper.sh") \
    >"$tmp/$helper.log" 2>&1 || helper_status=$?
  check "$helper with inherited ignored SIGPIPE exits $want_status" test "$helper_status" == "$want_status"
done
# plain_run BIN ARGS...: BIN with no terminal; stdout in $tmp/out, stderr
# in $tmp/err, the exit status in $plain_status.
plain_run() {
  plain_status=0
  "${tui_env[@]}" "$@" </dev/null >"$tmp/out" 2>"$tmp/err" || plain_status=$?
}
out_has() { grep -qF -- "$1" "$tmp/out"; }
err_first() { local line=""; [[ -s $tmp/err ]] && IFS= read -r line <"$tmp/err"; printf '%s' "$line"; }
# The logo rows read bin/lib/logo.txt itself and hold no copy of its lines.
# logo_drawn_count [FILE]: how many lines of the checkout's logo $tmp/out
# holds; FILE, $tmp/out by default, names other output.
logo="$repo/bin/lib/logo.txt"
mapfile -t logo_lines <"$logo"
check "the logo file holds lines" test "${#logo_lines[@]}" -gt 0
check "no logo line is blank" test "$(printf '%s\n' "${logo_lines[@]}" | grep -c '^[[:space:]]*$')" == 0
logo_drawn_count() {
  local line n=0
  for line in "${logo_lines[@]}"; do grep -qF -- "$line" "${1:-$tmp/out}" && n=$((n + 1)); done
  printf '%s\n' "$n"
}
logo_drawn() { test "$(logo_drawn_count "$@")" == "${#logo_lines[@]}"; }
# logo_at_edge [FILE]: every logo line in $tmp/out, or FILE, starts a row,
# or follows an escape, after exactly the library's content edge of spaces.
logo_edge="$(bash -c 'source "$1"; printf %s "$_vgs_tui_edge"' _ "$repo/bin/lib/tui.sh")"
check "the library's content edge is a column count" test "$logo_edge" -gt 0
logo_at_edge() {
  python3 -c 'import re, sys
o = open(sys.argv[1], encoding="utf-8").read()
edge = " " * int(sys.argv[2])
sys.exit(0 if all(re.search(r"(?:^|[\nA-Za-z])" + edge + re.escape(l) + r"\r?$", o, re.M) for l in open(sys.argv[3], encoding="utf-8").read().splitlines()) else 1)' "${1:-$tmp/out}" "$logo_edge" "$logo"
}
done_text="Done. Press any key to close."
failed_text() { printf 'The task failed. Press any key to close.'; }

# present: the prompt by exit code, none on 130 or under plain, the logo
# under full only, and the command's code as present's own. A refusal
# before anything ran, 69, closes on the prompt with neither word.
# Rows: name | presentation | code | prompt: done, failed, refused or none | logo: yes or no
rows=(
  "a success|full|0|done|yes"
  "a failure|full|1|failed|yes"
  "a refusal|full|69|refused|yes"
  "an exit of 130|full|130|none|yes"
  "a plain failure|plain|1|none|no"
  "a plain success|plain|0|none|no"
)
for row in "${rows[@]}"; do
  IFS='|' read -r name presentation code want_prompt want_logo <<<"$row"
  on_tty "$subject" present --presentation "$presentation" -- exits "$code"
  check "$name exits $code" test "$tty_status" == "$code"
  check "$name runs the command" out_has "ran $code"
  case "$want_prompt" in
    done) check "$name prompts Done" out_has "$done_text" ;;
    failed) check "$name prompts Failed" out_has "$(failed_text)" ;;
    refused)
      check "$name prompts a key" out_has "Press any key to close."
      check "$name prompts neither Done nor Failed" test "$(grep -cF -e 'Done.' -e 'The task failed.' "$tmp/out")" == 0
      ;;
    none) check "$name prompts nothing" test "$(grep -cF -e 'Done.' -e 'The task failed.' "$tmp/out")" == 0 ;;
  esac
  if [[ $want_logo == yes ]]; then
    check "$name draws every line of the logo" logo_drawn
    check "$name draws the logo at the content edge" logo_at_edge
  else check "$name draws no logo" test "$(logo_drawn_count)" == 0; fi
done

# The prompt is on /dev/tty: with present's stdout in a file, the terminal
# still shows it and the file holds only the command's output.
prompt_on_tty() { # BIN
  rm -f -- "$tmp/stdout"
  set +e
  { while printf x; do sleep 0.2; done; } |
    timeout 30 "${tui_env[@]}" script -qec "$(printf '%q ' "$1" present -- exits 1) >$(printf '%q' "$tmp/stdout")" /dev/null >"$tmp/out" 2>&1
  tty_status=${PIPESTATUS[1]}
  set -e
}
prompt_on_tty "$subject"
check "a redirected present exits with the code" test "$tty_status" == 1
check "a redirected present prompts on the terminal" out_has "$(failed_text)"
check "a redirected present keeps the prompt out of stdout" test "$(grep -cF 'The task failed.' "$tmp/stdout")" == 0
check "a redirected present's stdout holds the command's output" grep -qxF 'ran 1' "$tmp/stdout"

# argv reaches the command as a list, never through a shell.
rm -f -- "$tmp/argv" "$tmp/planted"
plain_run "$subject" present --presentation plain -- record 'a b' "\$(touch $tmp/planted)" ';' '*'
check "argv runs" test "$plain_status" == 0
check "argv arrives word for word" test "$(cat "$tmp/argv")" == "a b
\$(touch $tmp/planted)
;
*"
check "no argument ran as shell code" test ! -e "$tmp/planted"

# The exported paths: this checkout's library and logo, and no plugin
# identity for a core command even when the caller's environment had one.
plain_run env VGS_PLUGIN_ID=stale VGS_PLUGIN_DIR=/stale "$subject" present --presentation plain -- envdump
check "VGS_TUI_LIB is the checkout's library" grep -qxF "LIB=$repo/bin/lib/tui.sh" "$tmp/out"
check "VGS_TUI_LOGO is the checkout's logo" grep -qxF "LOGO=$repo/bin/lib/logo.txt" "$tmp/out"
check "a core command has no VGS_PLUGIN_ID" grep -qxF "ID=unset" "$tmp/out"
check "a core command has no VGS_PLUGIN_DIR" grep -qxF "DIR=unset" "$tmp/out"
# With no gum.env the shipped vgs colours are exported, which
# scripts/test-theme-gum.js pins; here only that the default path is quiet.
check "no gum.env warns nothing" test ! -s "$tmp/err"

# gum.env: every line KEY=#rrggbb with an accepted key, or none is used.
valid=$'GUM_CONFIRM_SELECTED_BACKGROUND=#aabbcc\nVGS_TUI_ACCENT=#FF5A36\nFOREGROUND=#000000\nBACKGROUND=#ffffff\nBORDER_FOREGROUND=#123456'
printf '%s\n' "$valid" >"$gum_env"
plain_run "$subject" present --presentation plain -- envdump
check "a valid gum.env exports a gum colour" grep -qxF "CONFIRM=#aabbcc" "$tmp/out"
check "a valid gum.env exports the accent" grep -qxF "ACCENT=#FF5A36" "$tmp/out"
check "a valid gum.env warns nothing" test ! -s "$tmp/err"
# KEY= is no colour: exported empty, which drops gum's own default.
empty_value_row() { # BIN
  printf '%s\n' "GUM_CONFIRM_SELECTED_BACKGROUND=" "VGS_TUI_ACCENT=#FF5A36" >"$gum_env"
  plain_run "$1" present --presentation plain -- envdump
  rm -f -- "$gum_env"
  grep -qxF "CONFIRM=" "$tmp/out" && grep -qxF "ACCENT=#FF5A36" "$tmp/out" && test ! -s "$tmp/err"
}
check "an empty gum.env value is exported empty beside the others, with no warning" empty_value_row "$subject"
# A bold name takes true alone: gum refuses to start on a bold value it
# cannot read, and only true is ever written.
bold_rows() { # BIN
  local accepted rejected
  printf '%s\n' "GUM_CHOOSE_CURSOR_BOLD=true" "VGS_TUI_ACCENT=#FF5A36" >"$gum_env"
  plain_run "$1" present --presentation plain -- printenv GUM_CHOOSE_CURSOR_BOLD
  accepted="$plain_status:$(cat "$tmp/out"):$(err_first)"
  printf '%s\n' "VGS_TUI_ACCENT=#FF5A36" "GUM_CHOOSE_CURSOR_BOLD=yes" >"$gum_env"
  plain_run "$1" present --presentation plain -- envdump
  rejected="$(grep -cxF "ACCENT=unset" "$tmp/out"):$(err_first)"
  rm -f -- "$gum_env"
  [[ $accepted == "0:true:" && $rejected == "1:vgshell-tui: gum-env=rejected line=2 path=$gum_env" ]]
}
check "a bold name is exported with true and refused with yes" bold_rows "$subject"
on_tty "$subject" present -- exits 0
# The accent wraps the logo: the clear, the accent's truecolor escape and the
# first line run together, and the reset follows the last line.
logo_accent() { python3 -c 'import re,sys; o = open(sys.argv[1], encoding="utf-8").read()
sys.exit(0 if "\033[3J\033[38;2;255;90;54m" + " " * int(sys.argv[4]) + sys.argv[2] in o and re.search(re.escape(sys.argv[3]) + "\r?\n\033\\[0m", o) else 1)' "$tmp/out" "${logo_lines[0]}" "${logo_lines[-1]}" "$logo_edge"; }
check "the logo is drawn in the theme accent" logo_accent
bad_lines=(
  "PATH=#000000"
  "GUM_CONFIRM_PROMPT_FOREGROUND=red"
  "GUM_CONFIRM_PROMPT_FOREGROUND=#aabbc"
  "GUM_CONFIRM_PROMPT_FOREGROUND=#aabbcc; touch $tmp/planted"
  "GUM_CONFIRM_PROMPT_FOREGROUND=\$(touch $tmp/planted)"
  "gum_confirm_prompt_foreground=#aabbcc"
  "FOREGROUND=true"
  "GUM_CONFIRM_PROMPT_BOLD=#aabbcc"
  "export GUM_CONFIRM_PROMPT_FOREGROUND=#aabbcc"
  " GUM_CONFIRM_PROMPT_FOREGROUND=#aabbcc"
  ""
)
for bad in "${bad_lines[@]}"; do
  printf '%s\n%s\n' "GUM_CONFIRM_SELECTED_BACKGROUND=#aabbcc" "$bad" >"$gum_env"
  plain_run "$subject" present --presentation plain -- envdump
  check "gum.env line [$bad] still runs the command" test "$plain_status" == 0
  check "gum.env line [$bad] exports no line of the file" grep -qxF "CONFIRM=unset" "$tmp/out"
  check "gum.env line [$bad] is named" test "$(err_first)" == "vgshell-tui: gum-env=rejected line=2 path=$gum_env"
  check "gum.env line [$bad] runs nothing" test ! -e "$tmp/planted"
done
rm -f -- "$gum_env"

# --plugin: the whole snapshot is copied, VGS_PLUGIN_DIR names the copy,
# argv[0] runs from it, and the copy is gone when present exits. The script
# removes the snapshot first, as a restart would, then sources a file beside
# it and one at the snapshot's root, where a plugin keeps its own programs
# and data, through VGS_PLUGIN_DIR.
plugin_snapshot() {
  rm -rf -- "$snap"; mkdir -p "$snap/tui"
  printf '#!/usr/bin/env bash\nset -e\nrm -rf -- %q\nsource "$VGS_PLUGIN_DIR/tui/helper.sh"\nsource "$VGS_PLUGIN_DIR/data.sh"\nprintf "id=%%s dir=%%s self=%%s args=%%s\\n" "$VGS_PLUGIN_ID" "$VGS_PLUGIN_DIR" "$0" "$*"\n' "$snap" >"$snap/tui/run.sh"
  printf 'echo helper-sourced\n' >"$snap/tui/helper.sh"
  printf 'echo root-data-sourced\n' >"$snap/data.sh"
  printf '#!/bin/sh\n' >"$snap/tui/noexec.sh"
  printf '#!/bin/sh\n' >"$snap/outside.sh"
  chmod +x "$snap/tui/run.sh" "$snap/outside.sh"
  ln -s -- "$stubs/exits" "$snap/tui/link.sh"
  printf '#!/bin/sh\necho $$ >%q\nexec sleep "$1"\n' "$tmp/child" >"$snap/tui/wait.sh"
  chmod +x "$snap/tui/wait.sh"
}
plugin_snapshot
on_tty "$subject" present --plugin acme.tui --dir "$snap" -- tui/run.sh 'x y'
check "a plugin script exits 0" test "$tty_status" == 0
check "a plugin script sources from the copy after the snapshot is gone" out_has "helper-sourced"
check "a plugin script reads its snapshot's root from the copy" out_has "root-data-sourced"
check "a plugin script sees its id, the copy, its own copy and its argument" \
  grep -qE "^id=acme\.tui dir=$rt/vgs-tui\.[^/ ]+ self=$rt/vgs-tui\.[^/ ]+/tui/run\.sh args=x y"$'\r?$' "$tmp/out"
check "the copy is removed when present exits" test -z "$(find "$rt" -mindepth 1 -maxdepth 1 -name 'vgs-tui.*')"

# A script outside the copied tui/ directory, or not executable, is refused
# under the Failed prompt, and its copy is removed too.
# Rows: argv[0] | reason
rows=(
  "outside.sh|outside-tui"
  "tui/../outside.sh|outside-tui"
  "/bin/true|outside-tui"
  "tui/missing.sh|outside-tui"
  "tui/link.sh|outside-tui"
  "tui/noexec.sh|not-executable"
)
for row in "${rows[@]}"; do
  IFS='|' read -r rel reason <<<"$row"
  plugin_snapshot
  on_tty "$subject" present --plugin acme.tui --dir "$snap" -- "$rel"
  check "script [$rel] exits 1" test "$tty_status" == 1
  check "script [$rel] is refused $reason" out_has "vgshell-tui: refused: script=$rel reason=$reason"
  check "script [$rel] is reported under the Failed prompt" out_has "$(failed_text)"
  check "script [$rel] leaves no copy" test -z "$(find "$rt" -mindepth 1 -maxdepth 1 -name 'vgs-tui.*')"
done
rm -rf -- "$snap"
on_tty "$subject" present --plugin acme.tui --dir "$snap" -- tui/run.sh
check "a missing snapshot is refused" out_has "vgshell-tui: refused: copy=$snap reason=failed"
check "a missing snapshot exits 1" test "$tty_status" == 1

# Ctrl-C: the terminal's interrupt byte, typed once the command runs, stops
# the command, and present exits 130 with no prompt and no copy left. The
# command sleeps 8 s, so a Ctrl-C that fails to reach it ends in a Done
# prompt instead of the timeout.
# on_tty_interrupt BIN ARGS...: as on_tty, with 0x03 typed once $tmp/child
# exists. The typist stops when the reader side has exited, which marks
# $tmp/reader-done, or after the reader's own 30 s deadline, so a command
# that never writes the marker ends the helper instead of hanging it.
on_tty_interrupt() {
  local cmd polls=0
  cmd="$(printf '%q ' "$@")"
  rm -f -- "$tmp/child" "$tmp/reader-done"
  set +e
  {
    while [[ ! -s $tmp/child && ! -e $tmp/reader-done ]] && ((polls++ < 600)); do sleep 0.05; done
    if [[ -s $tmp/child ]]; then printf '\003' || exit; fi
    while [[ ! -e $tmp/reader-done ]] && printf x; do sleep 0.2; done
  } | {
    timeout 30 "${tui_env[@]}" script -qec "$cmd" /dev/null >"$tmp/out" 2>&1
    st=$?
    : >"$tmp/reader-done"
    exit "$st"
  }
  tty_status=${PIPESTATUS[1]}
  set -e
}
child_gone() { local pid; pid="$(cat "$tmp/child" 2>/dev/null)"; [[ -n $pid ]] && ! kill -0 "$pid" 2>/dev/null; }
on_tty_interrupt "$subject" present -- waitint 8
check "a Ctrl-C'd command exits 130" test "$tty_status" == 130
check "a Ctrl-C'd command is stopped" child_gone
check "a Ctrl-C'd command prompts nothing" test "$(grep -cF -e 'Done.' -e 'The task failed.' "$tmp/out")" == 0
plugin_snapshot
on_tty_interrupt "$subject" present --plugin acme.tui --dir "$snap" -- tui/wait.sh 8
check "a Ctrl-C'd plugin script exits 130" test "$tty_status" == 130
check "a Ctrl-C'd plugin script is stopped" child_gone
check "a Ctrl-C'd plugin script prompts nothing" test "$(grep -cF -e 'Done.' -e 'The task failed.' "$tmp/out")" == 0
check "a Ctrl-C'd plugin script leaves no copy" test -z "$(find "$rt" -mindepth 1 -maxdepth 1 -name 'vgs-tui.*')"

# launch: setsid -f, which forks the terminal off so launch returns, then
# xdg-terminal-exec with the app-id of the size, the title and present's
# argv.
# launch_row NAME WANT_TERMINAL_ARGV_LINES ARGS...
launch_row() {
  local name="$1" want="$2"
  shift 2
  rm -f -- "$tmp/term" "$tmp/setsid"
  plain_run "$@"
  check "$name exits 0" test "$plain_status" == 0
  check "$name forks through setsid -f" test "$(cat "$tmp/setsid" 2>/dev/null)" == -f
  check "$name hands the terminal its argv" test "$(cat "$tmp/term" 2>/dev/null)" == "$want"
}
lines() { printf '%s\n' "$@"; }
launch_row "a default launch" "$(lines --app-id=org.vgs.tui "--title=VGS · Update x" -- "$subject" present --presentation full -- exits 0)" \
  "$subject" launch --title "Update x" -- exits 0
launch_row "a wide launch" "$(lines --app-id=org.vgs.tui.wide "--title=VGS · w" -- "$subject" present --presentation full -- exits 0)" \
  "$subject" launch --title w --size wide -- exits 0
launch_row "a tall plain launch" "$(lines --app-id=org.vgs.tui.tall "--title=VGS · t" -- "$subject" present --presentation plain -- exits 'a b')" \
  "$subject" launch --size tall --presentation plain --title t -- exits 'a b'
launch_row "a plugin launch" "$(lines --app-id=org.vgs.tui "--title=VGS · p" -- "$subject" present --presentation full --plugin acme.tui --dir "$snap" -- tui/run.sh)" \
  "$subject" launch --title p --plugin acme.tui --dir "$snap" -- tui/run.sh
launch_row "a relative snapshot" "$(lines --app-id=org.vgs.tui "--title=VGS · p" -- "$subject" present --presentation full --plugin acme.tui --dir "$tmp/./snapshot" -- tui/run.sh)" \
  env -C "$tmp" "$subject" launch --title p --plugin acme.tui --dir ./snapshot -- tui/run.sh
# The shell's marker stays behind: the terminal is the user's, not the
# shell's, and `vgshell pkg run` refuses a caller that carries it.
rm -f -- "$tmp/term-env"
plain_run env VGSHELL_RUNNER_PID=4242 "$subject" launch --title t -- exits 0
check "a launch from the shell hands the terminal no VGSHELL_RUNNER_PID" test "$(cat "$tmp/term-env" 2>/dev/null)" == unset
launch_row "vgshell tui present" "$(lines --app-id=org.vgs.tui "--title=VGS · exits" -- "$subject" present --presentation full -- exits 0)" \
  "$repo/bin/vgshell" tui present -- exits 0
launch_row "vgshell tui present with a title and a size" "$(lines --app-id=org.vgs.tui.tall "--title=VGS · Up" -- "$subject" present --presentation full -- "$stubs/exits" 1)" \
  "$repo/bin/vgshell" tui present --title Up --size tall -- "$stubs/exits" 1

# The headless presenter retains the shell marker and private channel and
# launch cannot supply a command. Only the test copy's package stand-in runs.
auto_root="$tmp/auto"
mkdir -p "$auto_root/bin" "$auto_root/shell"
cp -- "$subject" "$auto_root/bin/"
ln -s -- "$repo/bin/lib" "$auto_root/bin/lib"
# The private Settings key can record only the two fixed attended verbs.
# Keep the entire command in the disposable tree, including vgshell itself.
cat >"$auto_root/bin/vgshell" <<'SH'
#!/bin/sh
printf '%s\n' "$@" >"$XDG_RUNTIME_DIR/grant-argv"
test "$#" = 2 && test "$1" = sudo || exit 2
case "$2" in
  auto-on) exit 0 ;;
  auto-off) exit 130 ;;
  *) exit 2 ;;
esac
SH
chmod +x "$auto_root/bin/vgshell"
access_dir="$rt/access"
access_present=("$auto_root/bin/vgshell-tui" present --record core/auto-access --record-dir "$access_dir"
  --app-id org.vgs.tui --window-title "VGS · Auto update")
for row in 'auto-on|0' 'auto-off|130'; do
  IFS='|' read -r access_verb access_code <<<"$row"
  on_tty "${access_present[@]}" --run "$access_verb" -- "$auto_root/shell/../bin/vgshell" sudo "$access_verb"
  check "private access presents $access_verb alone" test "$(cat "$rt/grant-argv")" == "$(lines sudo "$access_verb")"
  check "private access preserves $access_verb exit" test "$tty_status" == "$access_code"
  check "private access returns without a second confirmation" test "$(grep -cF 'Press any key to close.' "$tmp/out")" == 0
  check "private access records $access_verb" python3 - "$access_dir/core@auto-access@$access_verb.ended.json" "$access_code" <<'PY'
import json, sys
with open(sys.argv[1]) as stream:
    record = json.load(stream)
assert record['key'] == 'core/auto-access' and record['state'] == 'ended' and record['code'] == int(sys.argv[2])
PY
done
rm -f -- "$rt/grant-argv"
for bad in 'sudo grant' 'sudo auto-on extra' 'pkg auto-off'; do
  read -r -a bad_args <<<"$bad"
  plain_run "${access_present[@]}" --run invalid -- "$auto_root/bin/vgshell" "${bad_args[@]}"
  check "private access refuses $bad" test "$plain_status" == 2
done
plain_run "${access_present[@]}" --run invalid -- record sudo auto-on
check "private access refuses a substituted executable" test "$plain_status" == 2
plain_run "${access_present[@]}" --run unwritable --record-dir "$auto_root/bin/vgshell" -- "$auto_root/bin/vgshell" sudo auto-on
check "private access refuses an unwritable run" test "$plain_status" == 1
check "refused requests never reach the grant stand-in" test ! -e "$rt/grant-argv"
cat >"$auto_root/bin/vgshell-pkg" <<'SH'
#!/bin/sh
test "$#" = 1 && test "$1" = auto-update && test "$VGSHELL_RUNNER_PID" = 4242 || exit 2
test -f "$VGS_TUI_OUTCOME" && test "$VGS_TUI_RECORD_KEY" = core/auto-update || exit 3
if read -r line; then exit 4; fi
exit 9
SH
chmod +x "$auto_root/bin/vgshell-pkg"
plain_run env VGSHELL_RUNNER_PID=4242 "$auto_root/bin/vgshell-tui" auto-update --run auto-1 -- record
check "a command appended to Auto update is refused" test "$plain_status" == 2
# setsid -f reports the fork, not the presenter's exit. Run the child
# synchronously in this private stub so its records are ready to read.
cat >"$auto_root/bin/setsid" <<'SH'
#!/bin/sh
test "$1" = -f || exit 2
shift
"$@"
exit 0
SH
chmod +x "$auto_root/bin/setsid"
plain_run env PATH="$auto_root/bin:$stubs:$base_path" VGSHELL_RUNNER_PID=4242 "$auto_root/bin/vgshell-tui" auto-update --run auto-1
check "the launcher waited for the headless presenter" test "$plain_status" == 0
auto_record="$rt/vgshell/tui/core@auto-update@auto-1"
check "the presenter retains each state and the command's exit" python3 - "$auto_record" <<'PY'
import json, sys
for state in ('starting', 'running', 'ended'):
    with open(sys.argv[1] + '.' + state + '.json') as stream:
        record = json.load(stream)
    assert record['state'] == state and record['run'] == 'auto-1'
    assert record['code'] == (9 if state == 'ended' else None)
PY
# An interrupted presenter can leave only its first record.
mv -- "$auto_record.starting.json" "$auto_record-crash.starting.json"
python3 - "$auto_record-crash.starting.json" <<'PY'
import json, sys
with open(sys.argv[1]) as stream:
    record = json.load(stream)
record['run'] = 'auto-1-crash'
with open(sys.argv[1], 'w') as stream:
    json.dump(record, stream, separators=(',', ':'))
PY
plain_run "$subject" reap
check "an interrupted start ends without a success code" python3 - "$auto_record-crash.ended.json" <<'PY'
import json, sys
with open(sys.argv[1]) as stream:
    record = json.load(stream)
assert record['state'] == 'ended' and record['code'] is None
PY
rm -f -- "$auto_record".*.json "$auto_record-crash.ended.json" "$rt/vgshell/tui/core@auto-update.lock"

# The exit record: present writes the running record before the command
# runs and the ended record, with the command's code, after it, and holds
# the key's lock meanwhile.
rdir="$rt/vgshell/tui"
stub during "ls -A \"\$1\" >\"$tmp/during\"; cat -- \"\$1\"/acme.tui@hello@*.running.json >\"$tmp/during-record\""
# leaver leaves a process behind that keeps every descriptor it was handed.
stub leaver "sleep 30 </dev/null >/dev/null 2>&1 & echo \$! >\"$tmp/leaver\""
# fdlocks counts the lock files it holds open.
stub fdlocks "for f in /proc/\$\$/fd/*; do readlink \"\$f\"; done | grep -c '\\.lock\$' >\"$tmp/fdlocks\""
title_words='VGS · Hi "q" \x'
record_opts=(--record acme.tui/hello --record-dir "$rdir" --app-id org.vgs.tui --window-title "$title_words")
# record_of FILE: the record's fields as one JSON line, timestamps replaced
# by whether each has the shape present writes, or `absent`.
record_of() {
  python3 - "$1" <<'PY'
import json, os, re, sys
path = sys.argv[1]
if not os.path.exists(path):
    print("absent"); sys.exit()
r = json.load(open(path))
stamp = re.compile(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$")
for k in ("startedAt", "endedAt"):
    if isinstance(r.get(k), str):
        r[k] = "stamp" if stamp.match(r[k]) else "malformed:" + r[k]
print(json.dumps(r, sort_keys=True))
PY
}
want_record() { # STATE CODE
  python3 -c 'import json,sys; s, c, t = sys.argv[1:]; print(json.dumps({"key": "acme.tui/hello", "run": "1-1", "state": s, "code": None if c == "null" else int(c), "startedAt": "stamp", "endedAt": None if s == "running" else "stamp", "window": {"appId": "org.vgs.tui", "title": t}}, sort_keys=True))' "$1" "$2" "$title_words"
}
mkdir -p "$rdir"
printf '{}\n' >"$rdir/acme.tui@hello@0-1.running.json"
printf '{}\n' >"$rdir/acme.tui@hello@0-2.ended.json"
printf '{}\n' >"$rdir/acme.tui@other@0-3.running.json"
: >"$rdir/acme.tui@hello@0-4.lock"
: >"$rdir/acme.tui@other@0-3.lock"
plain_run "$subject" present --presentation plain "${record_opts[@]}" --run 1-1 -- during "$rdir"
check "a recorded run exits with the command's code" test "$plain_status" == 0
check "the running record and the run lock are in place while the command runs" test "$(cat "$tmp/during")" == "$(printf '%s\n' acme.tui@hello.lock acme.tui@hello@0-2.ended.json acme.tui@hello@1-1.lock acme.tui@hello@1-1.running.json acme.tui@other@0-3.lock acme.tui@other@0-3.running.json)"
printf '%s\n' "$(cat "$tmp/during-record")" >"$tmp/during.json"
check "the running record carries the key, the run and the window" test "$(record_of "$tmp/during.json")" == "$(want_record running null)"
check "the ended record carries the command's code" test "$(record_of "$rdir/acme.tui@hello@1-1.ended.json")" == "$(want_record ended 0)"
check "the run removes its run lock and leaves its records, the key lock and another key's files alone" test "$(LC_ALL=C ls -A "$rdir")" == "$(printf '%s\n' acme.tui@hello.lock acme.tui@hello@1-1.ended.json acme.tui@hello@1-1.running.json acme.tui@other@0-3.lock acme.tui@other@0-3.running.json)"
rm -f -- "$rdir/acme.tui@other@0-3.lock"
plain_run "$subject" present --presentation plain "${record_opts[@]}" --run 1-2 -- exits 3
check "a failed recorded run exits with its code" test "$plain_status" == 3
check "the next run removes the last run's records and keeps its own" test "$(LC_ALL=C ls -A "$rdir" | grep 'acme\.tui@hello@')" == "$(printf '%s\n' acme.tui@hello@1-2.ended.json acme.tui@hello@1-2.running.json)"
check "the next run's ended record carries its code" test "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["code"])' "$rdir/acme.tui@hello@1-2.ended.json")" == 3
# A process the command leaves behind does not hold the key.
plain_run "$subject" present --presentation plain "${record_opts[@]}" --run 1-1 -- leaver
key_free() { flock -n "$rdir/acme.tui@hello.lock" true; }
check "a process the command left behind does not hold the key" key_free
[[ -s $tmp/leaver ]] && kill "$(cat "$tmp/leaver")" 2>/dev/null
# The command holds neither the key lock nor the run lock open.
plain_run "$subject" present --presentation plain "${record_opts[@]}" --run 1-1 -- fdlocks
check "the command inherits no lock" test "$(cat "$tmp/fdlocks")" == 0
# Another presenter of the key is refused before the logo, with no record.
exec {held}>>"$rdir/acme.tui@hello.lock"
flock "$held"
rm -f -- "$rdir"/*.json
plain_run "$subject" present "${record_opts[@]}" --run 1-1 -- exits 0
check "a presenter of a held key exits 75" test "$plain_status" == 75
check "a presenter of a held key names it" test "$(err_first)" == "vgshell-tui: refused: record=acme.tui/hello reason=busy"
check "a presenter of a held key runs nothing" test "$(grep -c 'ran 0' "$tmp/out")" == 0
check "a presenter of a held key draws no logo" test "$(logo_drawn_count)" == 0
check "a presenter of a held key writes no record" test -z "$(ls "$rdir" | grep '\.json$')"
exec {held}>&-
# A termination while the command runs ends the record with present's code.
rm -f -- "$tmp/child"
"${tui_env[@]}" "$subject" present --presentation plain "${record_opts[@]}" --run 1-1 -- waitint 2 </dev/null >/dev/null 2>&1 &
present_pid=$!
for _ in $(seq 1 100); do [[ -s $tmp/child ]] && break; sleep 0.05; done
kill -TERM "$present_pid"
term_status=0
wait "$present_pid" || term_status=$?
check "a terminated presenter exits 143" test "$term_status" == 143
check "a terminated presenter ends its record with 143" test "$(record_of "$rdir/acme.tui@hello@1-1.ended.json")" == "$(want_record ended 143)"
rm -f -- "$rdir"/*.json

# The package outcome channel: present makes one private empty file per
# recorded run, hands the command its path, its own pid and the run's key
# and id, keeps what the command wrote in the ended record only as
# PackageReview.packageOutcome judges it against the run and its code, and
# removes the file. A refused outcome leaves the record as before, after
# one keyed line.
stub outcome 'printf "%s %s %s %s\n" "$(stat -c %a "$VGS_TUI_OUTCOME")" "$(stat -c %s "$VGS_TUI_OUTCOME")" "$VGS_TUI_RECORD_KEY" "$VGS_TUI_RECORD_RUN" >"$OUTCOME_SEEN"
[ "$VGS_TUI_OUTCOME_PID" = "$PPID" ] && echo owner >>"$OUTCOME_SEEN"
[ -z "$2" ] || cat "$2" >"$VGS_TUI_OUTCOME"
exit "$1"'
stub channeldump 'printf "%s %s %s %s\n" "${VGS_TUI_OUTCOME-unset}" "${VGS_TUI_OUTCOME_PID-unset}" "${VGS_TUI_RECORD_KEY-unset}" "${VGS_TUI_RECORD_RUN-unset}"'
package_of() { python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(json.dumps(r.get("package","absent"), sort_keys=True))' "$1"; }
sorted_json() { python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1]), sort_keys=True))' "$1"; }
outcome_run() { # RUN CODE OUTCOME_TEXT
  rm -f -- "$tmp/outcome-seen" "$tmp/outcome-text"
  [[ -z $3 ]] || printf '%s' "$3" >"$tmp/outcome-text"
  plain_run env OUTCOME_SEEN="$tmp/outcome-seen" "$subject" present --presentation plain "${record_opts[@]}" --run "$1" -- outcome "$2" "${3:+$tmp/outcome-text}"
}
held_outcome='{"kind":"package-check-failed","manager":"aur","helper":"paru","package":"ttfx","status":1,"retry":{"originRun":"40-1","state":"available"}}'
outcome_run 40-1 1 "$held_outcome"
check "present hands the command a private empty outcome file, the key and the run" test "$(head -n 1 "$tmp/outcome-seen")" == "600 0 acme.tui/hello 40-1"
check "present names itself as the channel's owner" test "$(sed -n 2p "$tmp/outcome-seen")" == owner
check "the ended record carries the judged outcome" test "$(package_of "$rdir/acme.tui@hello@40-1.ended.json")" == "$(sorted_json "$held_outcome")"
check "the ended record keeps the command's code beside its outcome" test "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["code"])' "$rdir/acme.tui@hello@40-1.ended.json")" == 1
check "a judged outcome prints no diagnostic" test "$(grep -c 'package-outcome' "$tmp/err")" == 0
check "present removes its outcome file" test -z "$(ls -A "$rt" | grep '^vgs-tui-outcome\.' || :)"
oversized="$(python3 -c 'print("{\"kind\":\"package-skipped\",\"manager\":\"" + "a" * 5000 + "\"}")')"
while IFS='|' read -r run code text reason; do
  outcome_run "$run" "$code" "$text"
  check "outcome $run leaves the ended record without a package" test "$(package_of "$rdir/acme.tui@hello@$run.ended.json")" == '"absent"'
  if [[ -z $reason ]]; then
    check "outcome $run prints no diagnostic" test "$(grep -c 'package-outcome' "$tmp/err")" == 0
  else
    check "outcome $run is refused as $reason" grep -qxF "vgshell-tui: package-outcome=unavailable reason=$reason" "$tmp/err"
  fi
done <<ROWS
41-1|1||
42-1|1|{|json
43-1|1|{"kind":"package-installed","manager":"aur","helper":"paru"}|status
44-1|1|{"kind":"package-check-failed","manager":"aur","helper":"paru","package":"ttfx","status":1,"retry":{"originRun":"40-1","state":"available"}}|retry-run
45-1|0|$oversized|file
ROWS
plain_run env VGS_TUI_OUTCOME=/stale VGS_TUI_OUTCOME_PID=1 VGS_TUI_RECORD_KEY=a/b VGS_TUI_RECORD_RUN=1 "$subject" present --presentation plain -- channeldump
check "a run without a record hands no outcome channel, an inherited one included" test "$(cat "$tmp/out")" == "unset unset unset unset"
rm -f -- "$rdir"/*.json

# reap: a running record whose key no presenter holds is ended with a null
# code; a held key's record stays; a record reap cannot read is refused.
printf '%s\n' '{"key":"core/doctor","run":"5-1","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@5-1.running.json"
printf '%s\n' '{"key":"acme.tui/hello","run":"6-1","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/acme.tui@hello@6-1.running.json"
exec {held}>>"$rdir/acme.tui@hello.lock"
flock "$held"
: >"$rdir/core@doctor@5-1.lock"
: >"$rdir/acme.tui@hello@6-1.lock"
plain_run "$subject" reap
check "reap exits 0" test "$plain_status" == 0
check "reap names the run it ended" test "$(cat "$tmp/out")" == "reaped=core/doctor run=5-1"
check "reap ends the dead run with a null code" test "$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["state"], r["code"], r["endedAt"] is not None, r["startedAt"])' "$rdir/core@doctor@5-1.ended.json")" == "ended None True 2026-09-29T07:00:00.000Z"
check "reap removes the dead run's running record" test ! -e "$rdir/core@doctor@5-1.running.json"
check "reap removes the dead run's run lock" test ! -e "$rdir/core@doctor@5-1.lock"
check "reap leaves a held key's running record and run lock" test -e "$rdir/acme.tui@hello@6-1.running.json" -a -e "$rdir/acme.tui@hello@6-1.lock"
exec {held}>&-
rm -f -- "$rdir"/*.json "$rdir"/*@*@*.lock
# A presenter that died between its ended record and removing its running
# one: reap removes the running record and keeps the code.
printf '%s\n' '{"key":"core/doctor","run":"8-1","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@8-1.running.json"
printf '%s\n' '{"key":"core/doctor","run":"8-1","state":"ended","code":2,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":"2026-09-29T07:00:01.000Z","window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@8-1.ended.json"
: >"$rdir/core@doctor@8-1.lock"
plain_run "$subject" reap
check "reap of a run that already ended exits 0 and names nothing" test "$plain_status:$(cat "$tmp/out")" == "0:"
check "reap keeps the run's ended record and its code" test "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["code"])' "$rdir/core@doctor@8-1.ended.json")" == 2
check "reap removes the ended run's running record" test ! -e "$rdir/core@doctor@8-1.running.json"
check "reap removes the ended run's run lock" test ! -e "$rdir/core@doctor@8-1.lock"
rm -f -- "$rdir"/*.json
printf '{}\n' >"$rdir/core@doctor@7-1.running.json"
plain_run "$subject" reap
check "reap exits 1 on a record it cannot end" test "$plain_status" == 1
check "reap names the record it cannot end" test "$(err_first)" == "vgshell-tui: refused: reap=$rdir/core@doctor@7-1.running.json reason=malformed"
rm -f -- "$rdir"/*.json
plain_run env XDG_RUNTIME_DIR="$tmp/rt-none" "$subject" reap
check "reap with no record directory ends nothing" test "$plain_status:$(cat "$tmp/out")" == "0:"

# launch --record: present learns the record directory, the app-id and the
# window title, and launch returns once the run's record is there, behind a
# stub terminal that records its argv and starts the command.
stubs_run="$tmp/stubs-run"; mkdir -p "$stubs_run"
printf '#!/bin/sh\n: >"%s"; for a; do printf "%%s\\n" "$a" >>"%s"; done\nwhile [ "$1" != -- ]; do shift; done; shift\n"$@" </dev/null >/dev/null 2>&1 &\n' "$tmp/term" "$tmp/term" >"$stubs_run/xdg-terminal-exec"
chmod +x "$stubs_run/xdg-terminal-exec"
rm -f -- "$tmp/term"
plain_run env PATH="$stubs_run:$stubs:$base_path" "$subject" launch --title Hello --size wide --record acme.tui/hello --run 2-1 -- exits 4
check "a recorded launch exits 0 once the record is there" test "$plain_status" == 0
check "a recorded launch hands present the record, the directory and the window" test "$(cat "$tmp/term")" == "$(lines --app-id=org.vgs.tui.wide "--title=VGS · Hello" -- "$subject" present --presentation full --record acme.tui/hello --run 2-1 --record-dir "$rdir" --app-id org.vgs.tui.wide --window-title "VGS · Hello" -- exits 4)"
for _ in $(seq 1 100); do [[ -e $rdir/acme.tui@hello@2-1.ended.json ]] && break; sleep 0.05; done
check "the launched run ends its record with the command's code" test "$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["code"], r["window"]["appId"])' "$rdir/acme.tui@hello@2-1.ended.json")" == "4 org.vgs.tui.wide"
rm -f -- "$rdir"/*.json

# wait: one process blocks in flock on the run lock, so the presenter's
# release ends it with no poll in between, and exits with the ended record.
# flock_blocked PID: whether PID's child is a flock. A caller polls it
# every 0.01 s for at most 5 s, a bound on a wait's start.
flock_blocked() { [[ $(ps -o comm= --ppid "$1" 2>/dev/null) == flock ]]; }
wait_opts=(--record acme.tui/hello --run 10-1 --record-dir "$rdir" --app-id org.vgs.tui --window-title "$title_words")
rm -f -- "$tmp/child" "$tmp/wait-out" "$tmp/wait-err"
"${tui_env[@]}" "$subject" present --presentation plain "${wait_opts[@]}" -- waitint 1 </dev/null >/dev/null 2>&1 &
present_pid=$!
for _ in $(seq 1 100); do [[ -e $rdir/acme.tui@hello@10-1.running.json ]] && break; sleep 0.05; done
"${tui_env[@]}" "$subject" wait --record acme.tui/hello --run 10-1 >"$tmp/wait-out" 2>"$tmp/wait-err" &
wait_pid=$!
for ((n = 0; n < 500; n++)); do flock_blocked "$wait_pid" && break; sleep 0.01; done
check "wait blocks in flock while the presenter holds the lock" flock_blocked "$wait_pid"
present_status=0
wait "$present_pid" || present_status=$?
wait_status=0
wait "$wait_pid" || wait_status=$?
check "wait exits after the presenter exits" test "$present_status:$wait_status" == "0:0"
check "wait prints the ended record once" test "$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["key"], r["run"], r["state"], r["code"])' "$tmp/wait-out")" == "acme.tui/hello 10-1 ended 0"
check "no run lock is left once the run and its wait end" test ! -e "$rdir/acme.tui@hello@10-1.lock"
rm -f -- "$rdir"/*.json "$tmp/wait-out" "$tmp/wait-err"

printf '%s\n' '{"key":"core/doctor","run":"11-1","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@11-1.running.json"
: >"$rdir/core@doctor@11-1.lock"
plain_run "$subject" wait --record core/doctor --run 11-1
check "wait ends a dead presenter's run" test "$plain_status" == 0
check "wait prints the dead run's ended record" test "$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["state"], r["code"], r["endedAt"] is not None, r["startedAt"])' "$tmp/out")" == "ended None True 2026-09-29T07:00:00.000Z"
check "wait removes the dead run's running record" test ! -e "$rdir/core@doctor@11-1.running.json"
check "wait removes the dead run's run lock" test ! -e "$rdir/core@doctor@11-1.lock"
rm -f -- "$rdir"/*.json
plain_run "$subject" wait --record core/doctor --run 12-1
check "wait refuses a gone run with its own code" test "$plain_status" == 3
check "wait names a gone run" test "$(err_first)" == "vgshell-tui: refused: wait=core/doctor run=12-1 reason=gone"
check "a gone run's wait leaves no run lock" test ! -e "$rdir/core@doctor@12-1.lock"

# A wait that finds only the running record reads the records again under
# the key lock: reap may end the run, or a later run of the key remove its
# records, while the wait waits for that lock. The test holds the key lock,
# waits until the wait's flock is blocked on it, polling every 0.01 s for at
# most 5 s, changes the records as each of those would, and releases the
# lock.
# recheck_under_key BIN RUN CHANGE...: sets recheck_blocked and
# recheck_status, and leaves stdout in $tmp/out.
recheck_under_key() {
  local bin="$1" run="$2" pid n
  shift 2
  printf '%s\n' '{"key":"core/doctor","run":"'"$run"'","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@$run.running.json"
  exec {held}>>"$rdir/core@doctor.lock"
  flock "$held"
  # The wait does not inherit the test's hold on the key lock.
  "${tui_env[@]}" "$bin" wait --record core/doctor --run "$run" >"$tmp/out" 2>"$tmp/err" {held}>&- &
  pid=$!
  for ((n = 0; n < 500; n++)); do flock_blocked "$pid" && break; sleep 0.01; done
  recheck_blocked=0
  flock_blocked "$pid" && recheck_blocked=1
  "$@"
  exec {held}>&-
  recheck_status=0
  wait "$pid" || recheck_status=$?
}
# reap_ends RUN: reap has written the run's ended record and not yet
# removed its running one.
reap_ends() {
  sed -e 's/"state":"running"/"state":"ended"/' -e 's/"endedAt":null/"endedAt":"2026-09-29T07:00:01.000Z"/' "$rdir/core@doctor@$1.running.json" >"$rdir/core@doctor@$1.ended.json"
}
later_run_removes() { rm -f -- "$rdir/core@doctor@$1.running.json"; }
recheck_under_key "$subject" 17-1 reap_ends 17-1
check "a wait blocks on the key lock for a run with only its running record" test "$recheck_blocked" == 1
check "a wait prints the record reap wrote while it waited for the key lock" test "$recheck_status:$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["run"], r["endedAt"])' "$tmp/out")" == "0:17-1 2026-09-29T07:00:01.000Z"
recheck_under_key "$subject" 17-2 later_run_removes 17-2
check "a wait whose run a later run removed while it waited for the key lock is gone" test "$recheck_status:$(err_first)" == "3:vgshell-tui: refused: wait=core/doctor run=17-2 reason=gone"
rm -f -- "$rdir"/*.json "$rdir"/*@*@*.lock

# Back to back: run A of a key ends and run B of the same key starts at
# once, with a wait for A that the shell started while A was live. hold
# FIFO runs until the test opens FIFO for writing, so A and B end when the
# test says. The wait is stopped with SIGSTOP and continued by hand, so the
# order is fixed, not raced:
#   - gone: B runs to its end, which removes A's ended record, before A's
#     wait reads. The wait exits 3, the gone code, never 1.
#   - live: B's command still runs, and holds the key lock, when A's wait
#     reads. The wait prints A's ended record and exits while B's command
#     still holds.
# The shape repeats 50 times; every repetition must pass.
hold="$tmp/hold"
mkfifo -- "$hold"
stub hold 'exec cat -- "$1" >/dev/null'
b2b_opts=(--record acme.tui/b2b --record-dir "$rdir" --app-id org.vgs.tui --window-title t)
# b2b_held RUN: a presenter of acme.tui/b2b whose command holds; returns
# once the run's record is there, the point after which the shell starts a
# wait. Polls every 0.01 s for at most 5 s, a ceiling on a presenter's
# start. Sets held_pid.
b2b_held() {
  "${tui_env[@]}" "$subject" present --presentation plain "${b2b_opts[@]}" --run "$1" -- hold "$hold" </dev/null >/dev/null 2>&1 &
  held_pid=$!
  for _ in $(seq 1 500); do [[ -e $rdir/acme.tui@b2b@$1.running.json ]] && return 0; sleep 0.01; done
  return 1
}
# b2b_release: ends the held command and waits for its presenter. The
# write end opens once the command has opened the FIFO; the timeout ends a
# release no command ever reads.
b2b_release() { timeout 10 "$BASH" -c ': >"$1"' _ "$hold" || :; wait "$held_pid" || :; }
# b2b_waiter BIN RUN: a stopped `BIN wait` for RUN. Sets waiter_pid.
b2b_waiter() {
  "${tui_env[@]}" "$1" wait --record acme.tui/b2b --run "$2" >"$tmp/b2b-out" 2>"$tmp/b2b-err" &
  waiter_pid=$!
  kill -STOP "$waiter_pid"
}
# b2b_gone BIN A B: the gone shape. Sets b2b_result to the wait's exit
# status and first stderr line.
b2b_gone() {
  local status=0 line=""
  b2b_held "$2" || { b2b_result="presenter $2 never started"; return 0; }
  b2b_waiter "$1" "$2"
  b2b_release
  "${tui_env[@]}" "$subject" present --presentation plain "${b2b_opts[@]}" --run "$3" -- true </dev/null >/dev/null 2>&1 || :
  kill -CONT "$waiter_pid"
  wait "$waiter_pid" || status=$?
  [[ -s $tmp/b2b-err ]] && IFS= read -r line <"$tmp/b2b-err"
  b2b_result="$status|$line|$(cat "$tmp/b2b-out")"
}
# b2b_live BIN A B: the live shape. Sets b2b_result to the wait's exit
# status and the run and state of the record it printed, or `blocked` when
# the wait had not exited after 1000 polls, at least 10 s, while B held: a
# hang bound.
b2b_live() {
  local status=0 n
  b2b_held "$2" || { b2b_result="presenter $2 never started"; return 0; }
  b2b_waiter "$1" "$2"
  b2b_release
  b2b_held "$3" || { kill -CONT "$waiter_pid"; b2b_result="presenter $3 never started"; return 0; }
  kill -CONT "$waiter_pid"
  for ((n = 0; n < 1000; n++)); do kill -0 "$waiter_pid" 2>/dev/null || break; sleep 0.01; done
  if kill -0 "$waiter_pid" 2>/dev/null; then
    b2b_result=blocked
    b2b_release
    wait "$waiter_pid" || :
    return 0
  fi
  wait "$waiter_pid" || status=$?
  b2b_result="$status|$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["run"], r["state"])' "$tmp/b2b-out" 2>/dev/null)"
  b2b_release
}
b2b_passes=0 b2b_first=""
for ((i = 100; i < 150; i++)); do
  b2b_gone "$subject" "$i-1" "$i-2"
  gone="$b2b_result"
  b2b_live "$subject" "$i-3" "$i-4"
  live="$b2b_result"
  if [[ $gone == "3|vgshell-tui: refused: wait=acme.tui/b2b run=$i-1 reason=gone|" && $live == "0|$i-3 ended" ]]; then
    b2b_passes=$((b2b_passes + 1))
  elif [[ -z $b2b_first ]]; then
    b2b_first="run $i: gone=[$gone] live=[$live]"
  fi
done
echo "test-vgshell-tui: back-to-back=$b2b_passes/50${b2b_first:+ first-failure=$b2b_first}"
check "the back-to-back wait passes 50 times in a row" test "$b2b_passes" == 50
check "back-to-back runs leave no run lock" test -z "$(ls "$rdir" | grep '^acme\.tui@b2b@.*\.lock$')"
rm -f -- "$rdir"/acme.tui@b2b*

# Refusals before any terminal opens.
# Rows: exit | first stderr line | the command's words, space-delimited
rows=(
  "2|vgshell-tui: refused: title=missing|$subject launch -- exits 0"
  "2|vgshell-tui: refused: size=huge|$subject launch --title t --size huge -- exits 0"
  "2|vgshell-tui: refused: size=toString|$subject launch --title t --size toString -- exits 0"
  "2|vgshell-tui: refused: presentation=loud|$subject launch --title t --presentation loud -- exits 0"
  "2|vgshell-tui: refused: argument=exits|$subject launch --title t exits"
  "2|vgshell-tui: refused: separator=missing|$subject launch --title t"
  "2|vgshell-tui: refused: command=missing|$subject launch --title t --"
  "2|vgshell-tui: refused: option=--title value=missing|$subject launch --title"
  "2|vgshell-tui: refused: dir=missing plugin=acme.tui|$subject launch --title t --plugin acme.tui -- exits 0"
  "2|vgshell-tui: refused: plugin=missing dir=/x|$subject launch --title t --dir /x -- exits 0"
  "2|vgshell-tui: refused: argument=--title|$subject present --title t -- exits 0"
  "2|vgshell-tui: refused: argument=--size|$subject present --size wide -- exits 0"
  "2|vgshell-tui: refused: run=missing record=acme.tui/hello|$subject launch --title t --record acme.tui/hello -- exits 0"
  "2|vgshell-tui: refused: record=missing run=1-1|$subject launch --title t --run 1-1 -- exits 0"
  "2|vgshell-tui: refused: record=Acme.tui/x|$subject launch --title t --record Acme.tui/x --run 1 -- exits 0"
  "2|vgshell-tui: refused: record=acme.tui/a/b|$subject launch --title t --record acme.tui/a/b --run 1 -- exits 0"
  "2|vgshell-tui: refused: record=acme.tui|$subject launch --title t --record acme.tui --run 1 -- exits 0"
  "2|vgshell-tui: refused: run=1_1|$subject launch --title t --record a/b --run 1_1 -- exits 0"
  "2|vgshell-tui: refused: argument=--record-dir|$subject launch --title t --record-dir /x -- exits 0"
  "2|vgshell-tui: refused: argument=--app-id|$subject launch --title t --app-id org.vgs.tui -- exits 0"
  "2|vgshell-tui: refused: argument=--window-title|$subject launch --title t --window-title t -- exits 0"
  "2|vgshell-tui: refused: record=missing|$subject present --app-id org.vgs.tui -- exits 0"
  "2|vgshell-tui: refused: record-dir=missing|$subject present --record a/b --run 1 -- exits 0"
  "2|vgshell-tui: refused: record-dir=rel|$subject present --record a/b --run 1 --record-dir rel -- exits 0"
  "2|vgshell-tui: refused: app-id=missing|$subject present --record a/b --run 1 --record-dir /x -- exits 0"
  "2|vgshell-tui: refused: app-id=org/vgshell|$subject present --record a/b --run 1 --record-dir /x --app-id org/vgshell -- exits 0"
  "2|vgshell-tui: refused: window-title=missing-or-control|$subject present --record a/b --run 1 --record-dir /x --app-id org.vgs.tui -- exits 0"
  "2|vgshell-tui: refused: argument=x|$subject reap x"
  "2|vgshell-tui: refused: record=missing|$subject wait --run 1-1"
  "2|vgshell-tui: refused: run=missing record=a/b|$subject wait --record a/b"
  "2|vgshell-tui: refused: argument=x|$subject wait --record a/b --run 1-1 x"
  "2|vgshell-tui: refused: verb=frob|$subject frob"
  "2|vgshell-tui: refused: host=-oProxyCommand=x|$subject ssh --name n --host -oProxyCommand=x"
  "2|vgshell-tui: refused: host=-x|$subject ssh-session --name n --host -x"
  "2|vgshell-tui: refused: host=-x|$subject ssh-run -- -x"
  "2|vgshell-tui: refused: name=missing|$subject ssh --host h"
  "2|vgshell-tui: refused: host=missing|$subject ssh --name n"
  "2|vgshell-tui: refused: option=--host value=missing|$subject ssh --name n --host"
  "2|vgshell-tui: refused: argument=x|$subject ssh --name n --host h x"
  "2|vgshell-tui: refused: separator=missing|$subject ssh-run"
  "2|vgshell-tui: refused: argument=h|$subject ssh-run h"
  "2|vgshell-tui: refused: argument=b|$subject ssh-run -- a b"
  "2|vgshell-tui: refused: argument=x|$subject check x"
  "2|vgshell-tui: refused: verb=missing|$subject"
  "2|vgshell: refused: tui-subcommand=missing|$repo/bin/vgshell tui"
  "2|vgshell: refused: tui-subcommand=frob|$repo/bin/vgshell tui frob"
  "2|vgshell: refused: key=missing|$repo/bin/vgshell tui open"
  "2|vgshell: refused: argument=x|$repo/bin/vgshell tui open a/b x"
  "2|vgshell: refused: argument=x|$repo/bin/vgshell tui list x"
  "2|vgshell: refused: option=--title value=missing|$repo/bin/vgshell tui present --title"
  "2|vgshell: refused: argument=exits|$repo/bin/vgshell tui present exits"
  "2|vgshell: refused: command=missing|$repo/bin/vgshell tui present --"
  "2|vgshell-tui: refused: size=huge|$repo/bin/vgshell tui present --size huge -- exits 0"
)
for row in "${rows[@]}"; do
  IFS='|' read -r want_exit want_err words <<<"$row"
  read -r -a cmd <<<"$words"
  rm -f -- "$tmp/term"
  plain_run "${cmd[@]}"
  check "[${words#"$repo/"}] exits $want_exit" test "$plain_status" == "$want_exit"
  check "[${words#"$repo/"}] names [$want_err]" test "$(err_first)" == "$want_err"
  check "[${words#"$repo/"}] opens no terminal" test ! -e "$tmp/term"
done

# vgshell tui list and open: the shell's reply through a stub qs, which records
# the call vgshell handed it. The shell decides what is listed and opened.
stub qs "printf '%s\\n' \"\$*\" >\"$tmp/qs\"; printf 'qs log line\\n%s\\n' \"\$STUB_REPLY\""
printf '%s\n' "$$" >"$rt/vgshell.lock"
entries='[{"key":"acme.tui/hello","plugin":"acme.tui","name":"hello","title":"Hello","label":"Say hello","icon":"terminal","group":"Smoke"},{"key":"core/doctor","plugin":"core","name":"doctor","title":"Doctor","label":"Check the system","icon":"stethoscope","group":"System"}]'
listed="$(printf '%-32s %-16s %s\\n%-32s %-16s %s' acme.tui/hello Smoke 'Say hello' core/doctor System 'Check the system')"
# cli_row BIN REPLY WORDS WANT_EXIT WANT_STDOUT WANT_FIRST_STDERR WANT_QS_CALL:
# WANT_STDOUT holds printf %b escapes; returns 1 when a check failed.
cli_row() {
  local bin="$1" reply="$2" words want_exit="$4" want_out="$5" want_err="$6" want_call="$7" bad=0
  read -r -a words <<<"$3"
  rm -f -- "$tmp/qs"
  plain_run env STUB_REPLY="$reply" "$bin" "${words[@]}"
  [[ $plain_status == "$want_exit" ]] || bad=1
  [[ "$(cat "$tmp/out")" == "$(printf '%b' "$want_out")" ]] || bad=1
  [[ "$(err_first)" == "$want_err" ]] || bad=1
  [[ "$(cat "$tmp/qs" 2>/dev/null)" == "$want_call" ]] || bad=1
  return "$bad"
}
# rows: name | shell reply | vgshell words | exit | stdout | first stderr line | qs call
cli_rows=(
  "tui list prints a line per listed TUI|$entries|tui list|0|$listed||ipc --pid $$ call shell listTuis"
  "tui list with nothing listed prints nothing|[]|tui list|0|||ipc --pid $$ call shell listTuis"
  "tui list refuses a reply that is not a list|null|tui list|1||vgshell: refused: reply=malformed|ipc --pid $$ call shell listTuis"
  "tui list refuses an object reply|{\"key\":\"a/b\"}|tui list|1||vgshell: refused: reply=malformed|ipc --pid $$ call shell listTuis"
  "tui list refuses a row without a string label|[{\"key\":\"a/b\",\"group\":\"G\",\"label\":3}]|tui list|1||vgshell: refused: reply=malformed|ipc --pid $$ call shell listTuis"
  "tui list refuses a guard refusal as unparseable|refused: guard=unowned pid=1|tui list|1||vgshell: refused: reply=unparseable|ipc --pid $$ call shell listTuis"
  "tui open prints the shell's ok|ok|tui open acme.tui/hello|0|ok||ipc --pid $$ call shell openTui acme.tui/hello"
  "tui open refuses with the shell's refusal|refused: tui=acme.tui/nope reason=undeclared|tui open acme.tui/nope|1||vgshell: refused: tui=acme.tui/nope reason=undeclared|ipc --pid $$ call shell openTui acme.tui/nope"
)
# run_cli_rows BIN QUIET: every row through BIN; prints ok and FAIL lines
# unless QUIET is `quiet`; returns the number of failing rows.
run_cli_rows() {
  local row name reply words want_exit want_out want_err want_call red=0
  for row in "${cli_rows[@]}"; do
    IFS='|' read -r name reply words want_exit want_out want_err want_call <<<"$row"
    if cli_row "$1" "$reply" "$words" "$want_exit" "$want_out" "$want_err" "$want_call"; then
      [[ $2 == quiet ]] || ok "$name"
    else
      red=$((red + 1))
      [[ $2 == quiet ]] || fail "$name: exit=$plain_status stdout=$(cat "$tmp/out") stderr=$(err_first) qs=$(cat "$tmp/qs" 2>/dev/null)"
    fi
  done
  return "$red"
}
run_cli_rows "$repo/bin/vgshell" loud || true

# An older failed window: a failed run of acme.tui/fail waits at its Failed
# prompt, with its failure marker beside its records, on a pseudo-terminal
# that types no key until the row asks for one. A later run of another key
# of acme.tui removes the marker and the waiting window closes; a run of
# another plugin leaves it waiting. The fail and ok scripts come from a
# snapshot of their own.
fail_snap="$tmp/fail-snapshot"
mkdir -p "$fail_snap/tui"
printf '#!/bin/sh\nexit 1\n' >"$fail_snap/tui/fail.sh"
printf '#!/bin/sh\nexit 0\n' >"$fail_snap/tui/ok.sh"
chmod +x "$fail_snap/tui/fail.sh" "$fail_snap/tui/ok.sh"
fail_marker="$rdir/acme.tui@fail@30-1.failed"
# failed_window BIN: BIN's failed run in the background, with its output in
# $tmp/failed-out; sets failed_pid, whose status is the run's, and returns
# once the marker is there, polling every 0.05 s for at most 10 s, a ceiling
# on a presenter's start. The typist types one key each time $tmp/failed-key
# appears and stops once the run ended; timeout ends a run nothing closes.
failed_window() { # BIN
  local cmd n
  cmd="$(printf '%q ' "$1" present --plugin acme.tui --dir "$fail_snap" --record acme.tui/fail --run 30-1 --record-dir "$rdir" --app-id org.vgs.tui --window-title t -- tui/fail.sh)"
  rm -f -- "$tmp/failed-done" "$tmp/failed-key" "$fail_marker"
  {
    while [[ ! -e $tmp/failed-done ]]; do
      if [[ -e $tmp/failed-key ]]; then rm -f -- "$tmp/failed-key"; printf x; fi
      sleep 0.1
    done
  } | {
    timeout 30 "${tui_env[@]}" script -qec "$cmd" /dev/null >"$tmp/failed-out" 2>&1
    st=$?
    : >"$tmp/failed-done"
    exit "$st"
  } &
  failed_pid=$!
  for ((n = 0; n < 200; n++)); do [[ -e $fail_marker ]] && return 0; sleep 0.05; done
  return 1
}
# failed_gone: `closed` once the failed window's run ended, polling every
# 0.05 s for at most 3 s, a ceiling over the prompt's 0.2 s read timeout,
# not a measurement; else `waiting`.
failed_gone() {
  local n
  for ((n = 0; n < 60; n++)); do [[ -e $tmp/failed-done ]] && { echo closed; return; }; sleep 0.05; done
  echo waiting
}
# failed_close: a key closes a window still waiting, and the run is reaped.
# The key is typed once the prompt is drawn, polling every 0.05 s for at
# most 5 s: the prompt drops a key queued before it as a terminal reply.
failed_close() {
  local n
  for ((n = 0; n < 100; n++)); do grep -qF "$(failed_text)" "$tmp/failed-out" 2>/dev/null && break; sleep 0.05; done
  : >"$tmp/failed-key"
  wait "$failed_pid" || :
  rm -f -- "${rdir:?}"/acme.*@*.json
}
# later_run BIN ID NAME: a plain run of plugin ID's NAME, which runs ok.sh.
later_run() { # BIN ID NAME
  plain_run "$1" present --presentation plain --plugin "$2" --dir "$fail_snap" --record "$2/$3" --run 31-1 --record-dir "$rdir" --app-id org.vgs.tui --window-title t -- tui/ok.sh
}
check "a failed plugin run writes its failure marker beside its records" failed_window "$subject"
check "a failed plugin run waits at its Failed prompt" kill -0 "$failed_pid"
later_run "$subject" acme.other ok
check "a run of another plugin leaves the failed window waiting" test "$(failed_gone)" == waiting
check "a run of another plugin leaves the failure marker" test -e "$fail_marker"
later_run "$subject" acme.tui ok
check "a later run of the same plugin closes the failed window" test "$(failed_gone)" == closed
failed_status=0
wait "$failed_pid" || failed_status=$?
check "the closed failed window keeps its run's code" test "$failed_status" == 1
check "the closed failed window had shown its Failed prompt" grep -qF "$(failed_text)" "$tmp/failed-out"
check "the closed failed window leaves no marker" test ! -e "$fail_marker"
rm -f -- "${rdir:?}"/acme.*@*.json
# A key still closes a failed window, which then removes its own marker; a
# run that ends with 0 makes none.
failed_window "$subject" || fail "the failed window for the key row never wrote its marker"
failed_close
check "a failed window closed by a key removes its own marker" test ! -e "$fail_marker"
on_tty "$subject" present --plugin acme.tui --dir "$fail_snap" --record acme.tui/ok --run 32-1 --record-dir "$rdir" --app-id org.vgs.tui --window-title t -- tui/ok.sh
check "a plugin run that ends with 0 prompts Done" out_has "$done_text"
check "a plugin run that ends with 0 makes no failure marker" test -z "$(find "$rdir" -name '*.failed')"
rm -f -- "${rdir:?}"/acme.*@*.json

# With no xdg-terminal-exec on PATH, launch refuses before exec.
bare="$tmp/bare"; mkdir -p "$bare"
ln -s -- "$node_bin" "$bare/node"
for tool in bash readlink dirname awk; do
  tool_bin="$(command -v "$tool")" || { echo "test-vgshell-tui: status=not-measured missing=$tool"; exit 77; }
  ln -s -- "$tool_bin" "$bare/$tool"
done
plain_run env PATH="$bare" "$subject" launch --title t -- exits 0
check "no terminal launcher exits 69" test "$plain_status" == 69
check "no terminal launcher is named" test "$(err_first)" == "vgshell-tui: refused: terminal=missing"
# check: launch's own terminal test, which the shell runs before it answers.
plain_run env PATH="$bare" "$subject" check
check "check without a terminal launcher exits 69" test "$plain_status" == 69
check "check without a terminal launcher names it as launch does" test "$(err_first)" == "vgshell-tui: refused: terminal=missing"
plain_run "$subject" check
check "check with a terminal launcher on PATH exits 0" test "$plain_status" == 0
check "check with a terminal launcher prints nothing" test ! -s "$tmp/err"

# The ssh verbs, against a stub tmux and a stub ssh, each of which records
# its argv one element a line, tmux each call after a `call` line that names
# the TMUX and TMUX_PANE it saw. The stub tmux answers has-session by the
# file tmux-session, reads client PIDs from tmux-clients, prints the id @7
# for new-window, and fails named steps through fixture files. ssh exits
# with the code in ssh-code, 0 without one. No row reaches real tmux or ssh.
sshdir="$tmp/ssh"; ssh_stubs="$sshdir/stubs"; tmux_stubs="$sshdir/tmux"
mkdir -p "$ssh_stubs" "$tmux_stubs"
printf '#!/bin/sh\n: >"%s"; for a; do printf "%%s\\n" "$a" >>"%s"; done\nif [ -e "%s" ]; then exit "$(cat "%s")"; fi\n' \
  "$sshdir/ssh-argv" "$sshdir/ssh-argv" "$sshdir/ssh-code" "$sshdir/ssh-code" >"$ssh_stubs/ssh"
cat >"$tmux_stubs/tmux" <<TMUX
#!/bin/sh
{ printf 'call TMUX=%s TMUX_PANE=%s\n' "\${TMUX-unset}" "\${TMUX_PANE-unset}"; for a; do printf '%s\n' "\$a"; done; } >>"$sshdir/tmux-calls"
case "\$1" in
  has-session) [ -e "$sshdir/tmux-session" ] ;;
  list-clients)
    if [ -e "$sshdir/tmux-clients-fail" ]; then exit 1; fi
    if [ -e "$sshdir/tmux-clients" ]; then cat "$sshdir/tmux-clients"; fi ;;
  new-window) if [ -e "$sshdir/tmux-fail" ]; then exit 1; fi; printf '@7\n' ;;
  select-window) if [ -e "$sshdir/tmux-select-fail" ]; then exit 1; fi ;;
esac
TMUX
chmod +x "$ssh_stubs/ssh" "$tmux_stubs/tmux"
# A PATH with no tmux: the tools the subject and its library use, node for
# the theme judge, and the stub ssh.
notmux="$sshdir/notmux"; mkdir -p "$notmux"
ln -s -- "$node_bin" "$notmux/node"
for tool in bash readlink dirname awk cat; do ln -s -- "$(command -v "$tool")" "$notmux/$tool"; done
ssh_reset() {
  rm -f -- "${sshdir:?}/tmux-calls" "${sshdir:?}/ssh-argv" "${sshdir:?}/ssh-code" "${sshdir:?}/tmux-session" "${sshdir:?}/tmux-fail"
  rm -f -- "${sshdir:?}/tmux-clients" "${sshdir:?}/tmux-clients-fail" "${sshdir:?}/tmux-select-fail"
  rm -f -- "${tmp:?}/term" "${tmp:?}/setsid" "${tmp:?}/term-env" "${tmp:?}/term-launches"
}
host="attic-nas.tail-fixture.ts.net"
hostile="my box; \$(touch $sshdir/planted) #{host} 'q'"

# ssh: the terminal with a title and no app-id, so no window rule floats
# it, on ssh-session; no VGSHELL_RUNNER_PID. With an attached client,
# only create/select a window and return the first PID for core focus.
# ssh_launch_row BIN NAME [SESSION CLIENTS FAILURE]: records the launch
# and tmux calls. PIDs are synthetic; the test never probes their liveness.
ssh_launch_row() { # BIN NAME [SESSION CLIENTS FAILURE]
  ssh_reset
  [[ ${3:-no} == no ]] || : >"$sshdir/tmux-session"
  [[ -z ${4:-} ]] || printf '%s\n' "$4" >"$sshdir/tmux-clients"
  case "${5:-}" in
    clients) : >"$sshdir/tmux-clients-fail" ;;
    window) : >"$sshdir/tmux-fail" ;;
    select) : >"$sshdir/tmux-select-fail" ;;
  esac
  plain_run env VGSHELL_RUNNER_PID=4242 TMUX=/tmp/tmux-1/default,1,0 TMUX_PANE=%1 PATH="$tmux_stubs:$ssh_stubs:$stubs:$base_path" "$1" ssh --name "$2" --host "$host"
  ssh_reading="$plain_status $(cat "$tmp/setsid" 2>/dev/null || printf none)"
  ssh_calls="$(paste -sd '|' "$sshdir/tmux-calls" 2>/dev/null || echo none)"
  ssh_reply="$(cat "$tmp/out")"
  ssh_launches=0
  if [[ -e $tmp/term-launches ]]; then
    ssh_launches="$(wc -l <"$tmp/term-launches")" || return "$?"
  fi
}
unset_call="call TMUX=unset TMUX_PANE=unset"
ssh_launch_row "$subject" "$hostile"
check "ssh with no session exits 0 through setsid -w" test "$ssh_reading" == "0 -w"
check "ssh with no session opens one terminal" test "$ssh_launches" == 1
check "ssh with no session only queries tmux and prints no reply" test "$ssh_calls:$ssh_reply" == "$unset_call|has-session|-t|=tailnet:"
check "ssh hands the terminal a title, no app-id, and ssh-session with the name and host as data" \
  test "$(cat "$tmp/term")" == "$(lines "--title=$hostile" -- "$subject" ssh-session --name "$hostile" --host "$host")"
check "ssh hands the terminal no VGSHELL_RUNNER_PID" test "$(cat "$tmp/term-env")" == unset
# One table covers the attached-client decision, with the terminal stub
# recording exactly one launch and the tmux stub recording each operation.
for row in 'unattached||-w|1|' 'attached|4711|none|0|reused=tailnet pid=4711'; do
  IFS='|' read -r name clients flag launches reply <<<"$row"
  ssh_launch_row "$subject" "$hostile" yes "$clients"
  check "ssh $name client: exits 0 and terminal launch is $flag" test "$ssh_reading" == "0 $flag"
  check "ssh $name client: opens $launches terminals" test "$ssh_launches" == "$launches"
  want="$unset_call|has-session|-t|=tailnet|$unset_call|list-clients|-t|=tailnet|-F|#{client_pid}"
  if [[ $name == attached ]]; then
    check "ssh attached client: stdout is the exact core reply" cmp -s "$tmp/out" <(printf '%s\n' "$reply")
    want+="|$unset_call|new-window|-P|-F|#{window_id}|-t|=tailnet:|-n|my box; \$(touch $sshdir/planted) ##{host} 'q'|--|$subject|ssh-run|--|$host|$unset_call|select-window|-t|@7"
    check "ssh attached client treats the name as data" test ! -e "$sshdir/planted"
  else
    check "ssh unattached client: stdout is empty" test ! -s "$tmp/out"
    check "ssh unattached client opens one tiled terminal" test "$(cat "$tmp/term")" == "$(lines "--title=$hostile" -- "$subject" ssh-session --name "$hostile" --host "$host")"
  fi
  check "ssh $name client: exact tmux operations, no attach or option change" test "$ssh_calls" == "$want"
done
ssh_launch_row "$subject" attic-nas yes $'4711\n4812'
check "ssh with multiple attached clients returns only the first PID" test "$ssh_reply" == 'reused=tailnet pid=4711'
for failure in clients window select; do
  ssh_launch_row "$subject" attic-nas yes 4711 "$failure"
  check "ssh $failure failure refuses without terminal launch" test "$ssh_reading" == '1 none'
  check "ssh $failure failure returns no successful reuse reply" test -z "$ssh_reply"
done
ssh_reset
plain_run env PATH="$bare" "$subject" ssh --name n --host "$host"
check "ssh with no terminal launcher exits 69" test "$plain_status" == 69
check "ssh with no terminal launcher names it as launch does" test "$(err_first)" == "vgshell-tui: refused: terminal=missing"

# ssh confirms the terminal's start: behind a stub setsid that forks -f
# into the background and returns, as setsid -f does, and runs -w in
# place, a stub xdg-terminal-exec that exits 1 with its own words is a
# refused start, and one still running past the launcher's 1 s ceiling is
# a start. Its startup stdout must not enter TuiRunner's reply. The
# launcher leaves no file of its own behind either way.
# ssh_start BIN CASE: sets ssh_start_status, its first stderr line in
# ssh_start_first, and ssh_start_terminal to live or ended: whether the slow
# terminal, whose stub writes its pid and then sleeps 60 s, still ran when
# the launcher returned.
start_stubs="$sshdir/start"; mkdir -p "$start_stubs/failing" "$start_stubs/slow"
printf '#!/bin/sh\ncase "$1" in -f) shift; "$@" & exit 0 ;; -w) shift ;; esac\nexec "$@"\n' >"$start_stubs/setsid"
printf '#!/bin/sh\necho "xdg-terminal-exec: No valid terminal entry" >&2\nexit 1\n' >"$start_stubs/failing/xdg-terminal-exec"
printf '#!/bin/sh\necho "terminal startup log"\necho $$ >"%s"\nexec sleep 60\n' "$sshdir/slow-started" >"$start_stubs/slow/xdg-terminal-exec"
chmod +x "$start_stubs/setsid" "$start_stubs/failing/xdg-terminal-exec" "$start_stubs/slow/xdg-terminal-exec"
ssh_start() { # BIN CASE
  rm -f -- "${sshdir:?}/slow-started"
  plain_run env PATH="$tmux_stubs:$start_stubs/$2:$start_stubs:$stubs:$base_path" "$1" ssh --name n --host "$host"
  ssh_start_status="$plain_status" ssh_start_first="$(err_first)"
  [[ $2 != slow ]] || end_slow_terminal
}
# end_slow_terminal: sets ssh_start_terminal once the slow terminal wrote its
# pid, polled every 0.05 s for at most 5 s, a bound on a stub's start, and
# ends it.
end_slow_terminal() {
  local n pid
  ssh_start_terminal=ended
  for ((n = 0; n < 100; n++)); do [[ ! -s $sshdir/slow-started ]] || break; sleep 0.05; done
  [[ -s $sshdir/slow-started ]] || return 0
  pid="$(<"$sshdir/slow-started")"
  if proc_live "$pid"; then ssh_start_terminal=live; kill -KILL "$pid"; fi
}
ssh_start "$subject" failing
check "a terminal that exits 1 at its start refuses ssh with exit 1" test "$ssh_start_status" == 1
check "the refusal names the failed start" test "$ssh_start_first" == "vgshell-tui: refused: terminal=failed exit=1"
check "the refusal hands on xdg-terminal-exec's own words" grep -qxF "xdg-terminal-exec: No valid terminal entry" "$tmp/err"
check "a failed start leaves no file behind" test -z "$(find "$rt" -maxdepth 1 -name 'vgs-terminal.*')"
ssh_start "$subject" slow
check "a terminal still running at the ceiling is a start" test "$ssh_start_status" == 0
check "terminal startup stdout leaves the launcher reply empty" test ! -s "$tmp/out"
check "the launcher returns while the terminal still runs" test "$ssh_start_terminal" == live
check "a confirmed start leaves no file behind" test -z "$(find "$rt" -maxdepth 1 -name 'vgs-terminal.*')"
# A shell restart kills the launcher during its wait: once the terminal
# started, SIGKILL, which runs no trap. Nothing the launcher made stays.
# ssh_killed BIN: prints `left` when a vgs-terminal file stayed, else `none`.
ssh_killed() { # BIN
  local launcher n
  rm -f -- "${sshdir:?}/slow-started"
  "${tui_env[@]}" PATH="$tmux_stubs:$start_stubs/slow:$start_stubs:$stubs:$base_path" "$1" ssh --name n --host "$host" </dev/null >/dev/null 2>&1 &
  launcher=$!
  for ((n = 0; n < 100; n++)); do [[ ! -s $sshdir/slow-started ]] || break; sleep 0.05; done
  kill -KILL "$launcher" 2>/dev/null || :
  wait "$launcher" 2>/dev/null || :
  end_slow_terminal
  if [[ -n $(find "$rt" -maxdepth 1 -name 'vgs-terminal.*') ]]; then echo left; else echo none; fi
  find "$rt" -maxdepth 1 -name 'vgs-terminal.*' -delete
}
check "a launcher killed during its wait leaves no file behind" test "$(ssh_killed "$subject")" == none

# ssh-session by case. Rows: name | device name | PATH: notmux or tmux |
# a tailnet session: yes or no | then the tmux calls and the ssh argv,
# each `none` or its lines joined by `|`; a stub tmux runs no command, so
# ssh runs only with no tmux.
# ssh_session_calls BIN NAME PATH_KIND SESSION: sets ssh_calls and
# ssh_argv to what the stubs recorded, `|`-joined, and ssh_status.
ssh_session_calls() { # BIN NAME PATH_KIND SESSION
  local path
  ssh_reset
  [[ $4 == no ]] || : >"$sshdir/tmux-session"
  if [[ $3 == notmux ]]; then path="$ssh_stubs:$notmux"; else path="$tmux_stubs:$ssh_stubs:$stubs:$base_path"; fi
  plain_run env PATH="$path" TMUX=/tmp/tmux-1/default,1,0 TMUX_PANE=%1 "$1" ssh-session --name "$2" --host "$host"
  ssh_status="$plain_status"
  ssh_calls="$(paste -sd '|' "$sshdir/tmux-calls" 2>/dev/null || echo none)"
  ssh_argv="$(paste -sd '|' "$sshdir/ssh-argv" 2>/dev/null || echo none)"
}
window="my box; \$(touch $sshdir/planted) ##{host} 'q'"
rows=(
  "tmux absent runs ssh-run alone|attic-nas|notmux|no|none|--|$host"
  "a missing session is made with the device's window and its own status-right|attic-nas|tmux|no|$unset_call|has-session|-t|=tailnet|$unset_call|new-session|-s|tailnet|-n|attic-nas|--|$subject|ssh-run|--|$host|;|set-option|-t|=tailnet|status-right|#{window_name}|none"
  "a session present gets a new window, selected by its id, then attached|attic-nas|tmux|yes|$unset_call|has-session|-t|=tailnet|$unset_call|new-window|-P|-F|#{window_id}|-t|=tailnet:|-n|attic-nas|--|$subject|ssh-run|--|$host|$unset_call|select-window|-t|@7|$unset_call|attach-session|-t|=tailnet|none"
)
for row in "${rows[@]}"; do
  IFS='|' read -r name device path_kind session _ <<<"$row"
  want="${row#*|*|*|*|}"
  ssh_session_calls "$subject" "$device" "$path_kind" "$session"
  check "$name: exits 0" test "$ssh_status" == 0
  check "$name: the calls, with TMUX and TMUX_PANE unset for tmux" test "$ssh_calls|$ssh_argv" == "$want"
done
# ssh_window: the -n value of the recorded new-window call.
ssh_window() { sed -n '/^new-window$/,/^--$/p' "$sshdir/tmux-calls" | sed -n '/^-n$/{n;p;}'; }
ssh_session_calls "$subject" "$hostile" tmux yes
check "a hostile name reaches the window name with each # doubled, as one element" test "$(ssh_window)" == "$window"
check "a hostile name ran nothing" test ! -e "$sshdir/planted"
ssh_session_calls "$subject" "$hostile" notmux no
check "with no tmux a hostile name ran nothing" test ! -e "$sshdir/planted"

# ssh's exit 0 and 130 close at once; any other keeps the failure on
# screen, as a failed tmux step does. ssh gets `-- <host>`.
# ssh_run_prompt BIN CODE: ssh-run on a terminal with ssh exiting CODE;
# sets ssh_prompt to the prompt it showed, done, failed or none, and
# tty_status to its exit.
ssh_run_prompt() { # BIN CODE
  ssh_reset
  printf '%s\n' "$2" >"$sshdir/ssh-code"
  on_tty env PATH="$ssh_stubs:$stubs:$base_path" "$1" ssh-run -- "$host"
  if out_has "$(failed_text)"; then ssh_prompt=failed; elif out_has "$done_text"; then ssh_prompt=done; else ssh_prompt=none; fi
}
# Rows: ssh's exit | the prompt: 255 is ssh's own failure and 127 no ssh;
# any other code is the remote shell's last status, which a logout carries.
for row in "0|none" "130|none" "1|none" "255|failed" "127|failed"; do
  IFS='|' read -r code want <<<"$row"
  ssh_run_prompt "$subject" "$code"
  check "ssh-run with ssh exiting $code shows $want" test "$ssh_prompt" == "$want"
  check "ssh-run with ssh exiting $code exits $code" test "$tty_status" == "$code"
done
check "ssh-run hands ssh -- and the host" test "$(paste -sd '|' "$sshdir/ssh-argv")" == "--|$host"
ssh_reset
marker=vgs-second-0123456789abcdef0123456789abcdef.invalid
plain_run env PATH="$ssh_stubs:$stubs:$base_path" "$subject" ssh-run -- "$marker"
check "a missing second-network ticket fails closed" test "$plain_status" != 0
check "an opaque ticket never reaches ordinary ssh" test ! -e "$sshdir/ssh-argv"
plain_run env PATH="$ssh_stubs:$stubs:$base_path" "$subject" ssh-run -- "${marker%.invalid}"
check "an ordinary hostname stays ordinary" test "$(paste -sd '|' "$sshdir/ssh-argv")" == "--|${marker%.invalid}"
(
  host=$marker
  for session in no yes; do
    ssh_session_calls "$subject" "Second network" tmux "$session"
    check "second network keeps the opaque marker in tmux ($session)" \
      test "${ssh_calls#*|ssh-run|--|$marker}" != "$ssh_calls"
    check "tmux leaves second-network SSH in the terminal" test "$ssh_argv" == none
  done
)
ssh_reset
: >"$sshdir/tmux-session"; : >"$sshdir/tmux-fail"
on_tty env PATH="$tmux_stubs:$ssh_stubs:$stubs:$base_path" "$subject" ssh-session --name n --host "$host"
check "a failed new-window shows the failed prompt" out_has "$(failed_text)"
check "a failed new-window selects and attaches nothing" test "$(grep -c -e '^select-window$' -e '^attach-session$' "$sshdir/tmux-calls")" == 0

# A tree for a copy of bin/vgshell, bin/vgshell-tui or bin/vgshell-plugin-judge, as
# the runner CLI's mutant trees are built: the three files copied, so a
# control can rewrite one, and
# bin/lib, which holds the loader, and the theme judge, which renders
# present's colours with no gum.env, linked beside them. SHELL_DIR is
# linked as shell/, where launch reads the size table.
tui_tree() { # DIR SHELL_DIR
  mkdir -p "$1/bin"
  cp -- "$repo/bin/vgshell" "$repo/bin/vgshell-tui" "$repo/bin/vgshell-plugin-judge" "$1/bin/"
  ln -s -- "$repo/bin/lib" "$1/bin/lib"
  ln -s -- "$repo/bin/vgshell-theme-judge" "$1/bin/vgshell-theme-judge"
  ln -s -- "$2" "$1/shell"
}

# With the size table unreadable, launch refuses rather than guess an app-id.
mkdir -p "$tmp/no-table-shell/Core"
tui_tree "$tmp/no-table" "$tmp/no-table-shell"
rm -f -- "$tmp/term"
plain_run "$tmp/no-table/bin/vgshell-tui" launch --title t -- exits 0
check "an unreadable size table exits 1" test "$plain_status" == 1
check "an unreadable size table is named after the loader's line" grep -qxF "vgshell-tui: refused: size-table=unreadable exit=2" "$tmp/err"
check "an unreadable size table opens no terminal" test ! -e "$tmp/term"

# Independent terminals consume staged inputs after caller cancellation or
# launch timeout. The presenter's command must not inherit the self locks.
engine_inputs() { # BIN MODE
  local bin="$1" mode="$2" area source payload launch_pid status=0 i copied
  area="$(mktemp -d "$tmp/engine-inputs.XXXXXX")" || return 1
  source="$area/staged"; payload="$area/engine.deb"
  mkdir -p "$source/bin" "$area/helpers"
  cp "$subject" "$source/bin/vgshell-tui"
  cp -R "$repo/bin/lib" "$source/bin/lib"; ln -s "$repo/shell" "$source/shell"
  printf 'verified payload\n' >"$payload"
  cat >"$source/input.sh" <<'INPUT'
#!/bin/bash
set -e
cat "$1" >"$2/result"
printf '%s\n' "${BASH_SOURCE[0]}" >"$2/copied-path"
for fd in 8 9; do [[ ! -e /proc/$$/fd/$fd ]] || exit 64; done
INPUT
  cat >"$area/helpers/xdg-terminal-exec" <<'TERMINAL'
#!/bin/bash
set -eu
while [[ $1 != -- ]]; do shift; done
shift
area="${ENGINE_INPUT_AREA:?}"
: >"$area/ready"
for ((n=0; n<200; n++)); do [[ ! -e $area/go ]] || break; sleep 0.05; done
status=0
"$@" || status=$?
printf '%s\n' "$status" >"$area/done"
TERMINAL
  chmod +x "$area/helpers/xdg-terminal-exec"
  ln -s "$(command -v setsid)" "$area/helpers/setsid"
  exec 8>>"$area/self.lock"; flock 8
  exec 9>>"$area/runner.lock"; flock 9
  "${tui_env[@]}" PATH="$area/helpers:$base_path" ENGINE_INPUT_AREA="$area" "$bin" launch --title engine --presentation plain \
    --record core/curl-engine --run "engine-$mode" --engine-source "$source" --engine-payload "$payload" -- \
    "$BASH" "$source/input.sh" "$payload" "$area" >"$area/launch.log" 2>&1 &
  launch_pid=$!
  for ((i=0; i<200; i++)); do [[ ! -e $area/ready ]] || break; sleep 0.05; done
  if [[ ! -e $area/ready ]]; then wait "$launch_pid" || :; exec 8>&- 9>&-; return 1; fi
  [[ $mode != cancel ]] || kill -TERM "$launch_pid"
  wait "$launch_pid" || status=$?
  exec 8>&- 9>&-
  flock -w 2 "$area/self.lock" true || return 1
  rm -rf -- "${source:?}" "${payload:?}"
  : >"$area/go"
  for ((i=0; i<200; i++)); do [[ ! -e $area/done ]] || break; sleep 0.05; done
  [[ -s $area/done ]] || return 1
  [[ $(cat "$area/done") == 0 && $(cat "$area/result") == 'verified payload' ]] || return 1
  copied="$(cat "$area/copied-path")"
  [[ $copied == "$rt/vgs-engine."*/source/input.sh && ! -e ${copied%/source/input.sh} ]] || return 1
  if [[ $mode == cancel ]]; then [[ $status == 143 ]]; else [[ $status == 1 ]]; fi
}

engine_copy_owner() { # BIN
  local unowned
  unowned="$(mktemp -d "$tmp/unowned.XXXXXX")" || return 1
  : >"$unowned/keep"
  plain_run "$1" present --presentation plain --engine-copy "$unowned" -- true
  [[ $plain_status == 2 && -f $unowned/keep ]]
}

# Must-fail controls, each on a copy of one file in a copy of the tree.
# control NAME FILE NEEDLE REPLACEMENT: sets control_bin to the copy of FILE.
control() {
  local dir="$tmp/control-$1"
  tui_tree "$dir" "$repo/shell"
  check "the $1 control's text occurs once in $2" \
    python3 -c 'import sys; sys.exit(0 if open(sys.argv[1]).read().count(sys.argv[2]) == 1 else 1)' "$repo/bin/$2" "$3"
  python3 -c 'import sys; p, o, a, b = sys.argv[1:]; open(o, "w").write(open(p).read().replace(a, b))' "$repo/bin/$2" "$dir/bin/$2" "$3" "$4"
  check "the $1 mutant differs" test "$(cmp -s "$repo/bin/$2" "$dir/bin/$2"; echo $?)" == 1
  control_bin="$dir/bin/$2"
}

check "a presenter refuses cleanup of an unowned input directory" engine_copy_owner "$subject"
control engine-copy-owner vgshell-tui '|| bad_invocation "engine=copy-owner"' '|| :'
check "control: an unowned input directory cannot be accepted" test "$(engine_copy_owner "$control_bin" && echo accepted || echo refused)" == refused
control engine-timeout vgshell-tui 'start_ceiling=30' 'start_ceiling=1'
engine_timeout="$control_bin"
for mode in cancel timeout; do check "engine inputs survive caller $mode and exclude self locks" engine_inputs "$engine_timeout" "$mode"; done
control unmapped-engine-input vgshell-tui 'arg="${argv[i]}"' 'arg=""'
check "control: unchanged staged argv cannot survive caller cancellation" test "$(engine_inputs "$control_bin" cancel && echo survived || echo lost)" == lost

control sourced-gum-env vgshell-tui '  while IFS= read -r line || [[ -n $line ]]; do' '  source "$gum_env"; while false; do'
printf '%s\n' "GUM_CONFIRM_PROMPT_FOREGROUND=\$(touch $tmp/planted)" >"$gum_env"
plain_run "$control_bin" present --presentation plain -- exits 0
check "the sourced-gum-env mutant runs the planted line" test -e "$tmp/planted"
rm -f -- "$gum_env" "$tmp/planted"

# The prompt is the library's: this control's tree holds a copy of bin/lib
# rather than the link tui_tree makes, so the mutant never reaches the
# tracked file.
control_lib() { # NAME NEEDLE REPLACEMENT
  local dir="$tmp/control-$1"
  tui_tree "$dir" "$repo/shell"
  rm -- "$dir/bin/lib"
  cp -R -- "$repo/bin/lib" "$dir/bin/lib"
  check "the $1 control's text occurs once in lib/tui.sh" \
    python3 -c 'import sys; sys.exit(0 if open(sys.argv[1]).read().count(sys.argv[2]) == 1 else 1)' "$repo/bin/lib/tui.sh" "$2"
  python3 -c 'import sys; p, o, a, b = sys.argv[1:]; open(o, "w").write(open(p).read().replace(a, b))' "$repo/bin/lib/tui.sh" "$dir/bin/lib/tui.sh" "$2" "$3"
  check "the $1 mutant differs" test "$(cmp -s "$repo/bin/lib/tui.sh" "$dir/bin/lib/tui.sh"; echo $?)" == 1
  control_bin="$dir/bin/vgshell-tui"
}
# The outcome's footer names a package-test failure, and only the judged
# outcome reaches the record.
named_footer() { # BIN
  printf '%s' '{"kind":"package-check-failed","manager":"aur","helper":"paru","package":"ttfx","status":1,"retry":null}' >"$tmp/outcome-text"
  on_tty env OUTCOME_SEEN="$tmp/outcome-seen" "$1" present "${record_opts[@]}" --run 46-1 -- outcome 1 "$tmp/outcome-text"
}
named_footer "$subject"
check "a package-test failure's footer names it" out_has "Package tests failed. Press any key to close."
check "a package-test failure's footer is not the generic one" test "$(grep -cF 'The task failed.' "$tmp/out")" == 0
rm -f -- "$rdir"/*.json
# A retry without tests that ran and failed failed for another cause.
printf '%s' '{"kind":"package-check-failed","manager":"aur","helper":"paru","package":"ttfx","status":1,"retry":{"originRun":"45-9","state":"consumed"}}' >"$tmp/outcome-text"
on_tty env OUTCOME_SEEN="$tmp/outcome-seen" "$subject" present "${record_opts[@]}" --run 46-2 -- outcome 1 "$tmp/outcome-text"
check "a consumed retry's failure keeps the generic footer" out_has "The task failed. Press any key to close."
check "a consumed retry's failure stays in the record" test "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["package"]["retry"]["state"])' "$rdir/acme.tui@hello@46-2.ended.json")" == consumed
rm -f -- "$rdir"/*.json
control_lib generic-footer "    [[ \$outcome != package-check-failed ]] || words='Package tests failed.'" ''
named_footer "$control_bin"
check "the generic-footer mutant shows the generic footer" out_has "The task failed."
rm -f -- "$rdir"/*.json
control unjudged-outcome vgshell-tui '  judged="$(node "$root/bin/lib/pkg-outcome.js" "$outcome_file" "$record_run" "$1")" || return 0' '  judged="$(cat "$outcome_file")" || return 0'
printf '%s' '{"kind":"package-installed","manager":"aur","helper":"paru"}' >"$tmp/outcome-text"
plain_run env OUTCOME_SEEN="$tmp/outcome-seen" "$control_bin" present --presentation plain "${record_opts[@]}" --run 47-1 -- outcome 1 "$tmp/outcome-text"
check "the unjudged-outcome mutant keeps an outcome the judge refuses" test "$(package_of "$rdir/acme.tui@hello@47-1.ended.json")" != '"absent"'
rm -f -- "$rdir"/*.json
control_lib stdout-prompt '"$(vgs_tui_sgr "${VGS_TUI_DANGER:-}" 31)" "$words" >/dev/tty' '"$(vgs_tui_sgr "${VGS_TUI_DANGER:-}" 31)" "$words"'
prompt_on_tty "$control_bin"
check "the stdout-prompt mutant keeps the prompt off the terminal" test "$(grep -cF 'The task failed.' "$tmp/out")" == 0
check "the stdout-prompt mutant writes the prompt to stdout" grep -qF 'The task failed.' "$tmp/stdout"

# The prompt's marker wait is the library's: a copy that waits for a key
# alone leaves the failed window waiting after a later run of its plugin.
control_lib key-only-prompt '    while [[ -e $marker ]]; do' '    while true; do'
failed_window "$control_bin" || fail "the key-only-prompt mutant's failed window never wrote its marker"
later_run "$control_bin" acme.tui ok
check "the key-only-prompt mutant leaves the failed window waiting" test "$(failed_gone)" == waiting
failed_close

control kept-failure-marker vgshell-tui 'then rm -f -- "${window_dir:?}/${record_key%%/*}@"*.failed; fi' 'then :; fi'
failed_window "$control_bin" || fail "the kept-failure-marker mutant's failed window never wrote its marker"
later_run "$control_bin" acme.tui ok
check "the kept-failure-marker mutant leaves the failed window waiting" test "$(failed_gone)" == waiting
failed_close

control any-plugin-marker vgshell-tui 'rm -f -- "${window_dir:?}/${record_key%%/*}@"*.failed' 'rm -f -- "${window_dir:?}/"*.failed'
failed_window "$control_bin" || fail "the any-plugin-marker mutant's failed window never wrote its marker"
later_run "$control_bin" acme.other ok
check "the any-plugin-marker mutant closes the failed window on another plugin's run" test "$(failed_gone)" == closed
wait "$failed_pid" || :
rm -f -- "${rdir:?}"/acme.*@*.json

control colour-only-line vgshell-tui 'gum_colour_line="^($_vgs_tui_gum_colours|VGS_TUI_$_vgs_tui_upper+)=(#$_vgs_tui_hex{6})?\$"' \
  'gum_colour_line="^($_vgs_tui_gum_colours|VGS_TUI_$_vgs_tui_upper+)=(#$_vgs_tui_hex{6})\$"'
check "the colour-only-line mutant fails the empty value row" test "$(empty_value_row "$control_bin" && echo green || echo red)" == red
control no-bold-line vgshell-tui '    elif [[ $line =~ $gum_colour_line || $line =~ $gum_bold_line ]]; then' '    elif [[ $line =~ $gum_colour_line ]]; then'
check "the no-bold-line mutant fails the bold rows" test "$(bold_rows "$control_bin" && echo green || echo red)" == red
control any-bold-value vgshell-tui 'gum_bold_line="^($_vgs_tui_gum_bolds)=true\$"' 'gum_bold_line="^($_vgs_tui_gum_bolds)=[^=]*\$"'
check "the any-bold-value mutant fails the bold rows" test "$(bold_rows "$control_bin" && echo green || echo red)" == red

control shell-string vgshell-tui 'else "${argv[@]}" 8>&- 9>&-; fi' 'else bash -c "${argv[*]}" 8>&- 9>&-; fi'
rm -f -- "$tmp/argv"
plain_run "$control_bin" present --presentation plain -- record 'a b' "\$(touch $tmp/planted)"
check "the shell-string mutant runs an argument as shell code" test -e "$tmp/planted"
rm -f -- "$tmp/planted"

printf '%s\n' "VGS_TUI_ACCENT=#FF5A36" >"$gum_env"
control plain-logo vgshell-tui $'    printf \'\\033[H\\033[2J\\033[3J%s\' "$(vgs_tui_sgr "${VGS_TUI_ACCENT:-}" 33)"\n' $'    printf \'\\033[H\\033[2J\\033[3J\'\n'
on_tty "$control_bin" present -- exits 0
check "the plain-logo mutant fails the accent check" test "$(logo_accent && echo accent || echo plain)" == plain
control unreset-logo vgshell-tui $'    (( ${#logo_lines[@]} == 0 )) || printf \'%s\\n\' "${logo_lines[@]/#/$edge}"\n    printf \'\\033[0m\\n\'\n' $'    (( ${#logo_lines[@]} == 0 )) || printf \'%s\\n\' "${logo_lines[@]/#/$edge}"\n    printf \'\\n\'\n'
on_tty "$control_bin" present -- exits 0
check "the unreset-logo mutant fails the accent check" test "$(logo_accent && echo accent || echo unreset)" == unreset
rm -f -- "$gum_env"

control first-logo-line vgshell-tui '    mapfile -t logo_lines <"$logo" || :' '    mapfile -t -n 1 logo_lines <"$logo" || :'
on_tty "$control_bin" present -- exits 0
check "the first-logo-line mutant draws the logo's first line" test "$(logo_drawn_count)" -gt 0
check "the first-logo-line mutant fails the whole-logo check" test "$(logo_drawn && echo drawn || echo short)" == short

control frame-edge-logo vgshell-tui $'printf -v edge \'%*s\' "$_vgs_tui_edge" \'\'' "edge=''"
on_tty "$control_bin" present -- exits 0
check "the frame-edge-logo mutant draws the whole logo" logo_drawn
check "the frame-edge-logo mutant fails the content-edge check" test "$(logo_at_edge && echo edge || echo frame)" == frame

# A presenter that draws another drawing: its tree's copy of bin/lib holds
# a logo.txt whose last line differs from the checkout's.
other_logo="$tmp/control-other-logo"
tui_tree "$other_logo" "$repo/shell"
rm -- "$other_logo/bin/lib"
cp -R -- "$repo/bin/lib" "$other_logo/bin/lib"
python3 -c 'import sys; p = sys.argv[1]; l = open(p).read().split("\n"); l[-2] = l[-2].translate({ord("█"): "▓", ord("░"): "▒"}); open(p, "w").write("\n".join(l))' "$other_logo/bin/lib/logo.txt"
check "the other-logo mutant differs" test "$(cmp -s "$logo" "$other_logo/bin/lib/logo.txt"; echo $?)" == 1
on_tty "$other_logo/bin/vgshell-tui" present -- exits 0
check "the other-logo mutant fails the whole-logo check" test "$(logo_drawn && echo drawn || echo short)" == short

# The helper's own control: a command that exits without writing the marker,
# under the plain presentation so nothing waits for a key, ends the helper
# with its own status, not the 124 of the reader's deadline, and the Ctrl-C
# checks fail for it.
on_tty_interrupt "$subject" present --presentation plain -- exits 0
check "a command without the marker ends the helper with its own status, which fails the Ctrl-C exit check" test "$tty_status" == 0
check "a command without the marker fails the Ctrl-C stop check" test "$(child_gone && echo gone || echo absent)" == absent

control ignored-interrupt vgshell-tui $'\n    trap : INT\n' $'\n    trap \'\' INT\n'
on_tty_interrupt "$control_bin" present -- waitint 8
check "the ignored-interrupt mutant lets the command outlive Ctrl-C" test "$tty_status" == 0
check "the ignored-interrupt mutant prompts Done" out_has "$done_text"

control snapshot-dir vgshell-tui 'if copy_plugin; then export VGS_PLUGIN_DIR="$copy_dir"' 'if copy_plugin; then export VGS_PLUGIN_DIR="$plugin_dir"'
plugin_snapshot
on_tty "$control_bin" present --plugin acme.tui --dir "$snap" -- tui/run.sh
check "the snapshot-dir mutant loses the sourced file with the snapshot" test "$(grep -c helper-sourced "$tmp/out")" == 0

control tui-only-copy vgshell-tui 'cp -R -- "$plugin_dir/." "$copy_dir/"' 'cp -R -- "$plugin_dir/tui" "$copy_dir/tui"'
plugin_snapshot
on_tty "$control_bin" present --plugin acme.tui --dir "$snap" -- tui/run.sh
check "the tui-only-copy mutant loses the snapshot's root file" test "$(grep -c root-data-sourced "$tmp/out")" == 0

control one-app-id vgshell-tui 'process.stdout.write(layer.TUI_WINDOWS[size].appId);' 'process.stdout.write(layer.TUI_WINDOWS["default"].appId);'
rm -f -- "$tmp/term"
plain_run "$control_bin" launch --title w --size wide -- exits 0
check "the one-app-id mutant opens a wide TUI as default" grep -qxF -- --app-id=org.vgs.tui "$tmp/term"

control dropped-size vgshell '--size "$size" --presentation full' '--presentation full'
rm -f -- "$tmp/term"
plain_run "$control_bin" tui present --size tall -- exits 0
check "the dropped-size mutant opens a tall TUI as default" grep -qxF -- --app-id=org.vgs.tui "$tmp/term"

control attached-terminal vgshell-tui '  setsid -f xdg-terminal-exec' '  exec setsid xdg-terminal-exec'
rm -f -- "$tmp/term" "$tmp/setsid"
plain_run "$control_bin" launch --title t -- exits 0
check "the attached-terminal mutant does not fork the terminal off" test "$(cat "$tmp/setsid" 2>/dev/null)" != -f

control open-reply vgshell 'reply="$(ipc shell openTui "$1")" || exit $?' 'reply="$(ipc shell openTui "$1")" && reply=ok || exit $?'
check "the open-reply mutant fails a tui open row" test "$(run_cli_rows "$control_bin" quiet >/dev/null && echo green || echo red)" == red

control list-lines vgshell-plugin-judge 'e.key.padEnd(32)' 'e.label.padEnd(32)'
check "the list-lines mutant fails a tui list row" test "$(run_cli_rows "$tmp/control-list-lines/bin/vgshell" quiet >/dev/null && echo green || echo red)" == red

control unshaped-reply vgshell-plugin-judge 'if (!Array.isArray(entries) || ' 'if (false && '
check "the unshaped-reply mutant fails a tui list row" test "$(run_cli_rows "$tmp/control-unshaped-reply/bin/vgshell" quiet >/dev/null && echo green || echo red)" == red

control runner-marker vgshell-tui $'  unset VGSHELL_RUNNER_PID\n' ''
rm -f -- "$tmp/term-env"
plain_run env VGSHELL_RUNNER_PID=4242 "$control_bin" launch --title t -- exits 0
check "the runner-marker mutant hands the terminal the shell's marker" test "$(cat "$tmp/term-env" 2>/dev/null)" == 4242

control unchecked-terminal vgshell-tui 'bad_invocation "argument=$1"; require_terminal ;;' 'bad_invocation "argument=$1"; : ;;'
plain_run env PATH="$bare" "$control_bin" check
check "the unchecked-terminal mutant answers check without a terminal launcher" test "$plain_status" == 0

# A launcher whose terminal never starts the presenter reports it silent,
# on a copy with a one-second ceiling behind the stub terminal that starts
# nothing; the no-wait mutant returns at once with no record.
control short-ceiling vgshell-tui 'start_ceiling=30' 'start_ceiling=1'
plain_run "$control_bin" launch --title t --record acme.tui/hello --run 3-1 -- exits 0
check "a launch whose presenter never writes exits 1" test "$plain_status" == 1
check "a launch whose presenter never writes names the terminal silent" test "$(err_first)" == "vgshell-tui: refused: terminal=silent run=3-1"
control no-wait vgshell-tui '  [[ -z $record_key ]] || await_record' '  :'
plain_run "$control_bin" launch --title t --record acme.tui/hello --run 3-1 -- exits 0
check "the no-wait mutant returns 0 with no record" test "$plain_status:$(ls "$rdir" | grep -c '3-1')" == "0:0"
control unended-record vgshell-tui '  if [[ $record_active == 1 ]]; then record_end "${ran_code:-$status}"; fi' '  :'
plain_run "$control_bin" present --presentation plain "${record_opts[@]}" --run 1-1 -- exits 0
check "the unended-record mutant leaves no ended record" test ! -e "$rdir/acme.tui@hello@1-1.ended.json"
rm -f -- "$rdir"/*.json
control inherited-lock vgshell-tui 'then "${argv[@]}" {record_fd}>&- {run_fd}>&- 8>&- 9>&-; else' 'then "${argv[@]}" {run_fd}>&- 8>&- 9>&-; else'
plain_run "$control_bin" present --presentation plain "${record_opts[@]}" --run 1-1 -- leaver
check "the inherited-lock mutant leaves the key held by the process left behind" test "$(key_free && echo free || echo held)" == held
[[ -s $tmp/leaver ]] && kill "$(cat "$tmp/leaver")" 2>/dev/null
rm -f -- "$rdir"/*.json
control inherited-run-lock vgshell-tui 'then "${argv[@]}" {record_fd}>&- {run_fd}>&- 8>&- 9>&-; else' 'then "${argv[@]}" {record_fd}>&- 8>&- 9>&-; else'
plain_run "$control_bin" present --presentation plain "${record_opts[@]}" --run 1-1 -- fdlocks
check "the inherited-run-lock mutant hands the command the run lock" test "$(cat "$tmp/fdlocks")" == 1
rm -f -- "$rdir"/*.json
control kept-run-lock vgshell-tui '  [[ -z $run_lock ]] || rm -f -- "$run_lock"' '  :'
plain_run "$control_bin" present --presentation plain "${record_opts[@]}" --run 1-1 -- exits 0
check "the kept-run-lock mutant leaves the run lock's name" test -e "$rdir/acme.tui@hello@1-1.lock"
rm -f -- "$rdir"/*.json "$rdir"/*@*@*.lock
control unlocked vgshell-tui 'flock -n -E 75 "$record_fd" || status=$?' ':'
exec {held}>>"$rdir/acme.tui@hello.lock"
flock "$held"
plain_run "$control_bin" present --presentation plain "${record_opts[@]}" --run 1-1 -- exits 0
check "the unlocked mutant runs a second presenter of a held key" test "$plain_status" == 0
exec {held}>&-
rm -f -- "$rdir"/*.json
control stale-kept vgshell-tui '    if [[ -e $stale ]]; then rm -f -- "$stale"; fi' '    :'
printf '{}\n' >"$rdir/acme.tui@hello@0-1.running.json"
: >"$rdir/acme.tui@hello@0-4.lock"
plain_run "$control_bin" present --presentation plain "${record_opts[@]}" --run 1-1 -- exits 0
check "the stale-kept mutant keeps a dead presenter's running record" test -e "$rdir/acme.tui@hello@0-1.running.json"
check "the stale-kept mutant keeps an earlier run's lock" test -e "$rdir/acme.tui@hello@0-4.lock"
rm -f -- "$rdir"/*.json "$rdir"/*@*@*.lock
control reap-held vgshell-tui '      75) continue ;;' '      75) ;;'
printf '%s\n' '{"key":"acme.tui/hello","run":"6-1","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/acme.tui@hello@6-1.running.json"
exec {held}>>"$rdir/acme.tui@hello.lock"
flock "$held"
plain_run "$control_bin" reap
check "the reap-held mutant ends a live presenter's record" test -e "$rdir/acme.tui@hello@6-1.ended.json"
exec {held}>&-
rm -f -- "$rdir"/*.json
control reap-ended vgshell-tui '    if [[ -e $record_dir/$stem@$run.ended.json ]]; then' '    if false; then'
printf '%s\n' '{"key":"core/doctor","run":"8-1","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@8-1.running.json"
printf '%s\n' '{"key":"core/doctor","run":"8-1","state":"ended","code":2,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":"2026-09-29T07:00:01.000Z","window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@8-1.ended.json"
plain_run "$control_bin" reap
check "the reap-ended mutant replaces a run's code with null" test "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["code"])' "$rdir/core@doctor@8-1.ended.json")" == None
rm -f -- "$rdir"/*.json
control wait-unlocked vgshell-tui '  flock "$run_fd" || {' '  : || {'
printf '%s\n' '{"key":"core/doctor","run":"13-1","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@13-1.running.json"
exec {held}>>"$rdir/core@doctor@13-1.lock"
flock "$held"
plain_run "$control_bin" wait --record core/doctor --run 13-1
check "the wait-unlocked mutant returns before the presenter releases the run lock" test "$plain_status" == 0
check "the wait-unlocked mutant ends a live presenter's record" test -e "$rdir/core@doctor@13-1.ended.json"
exec {held}>&-
rm -f -- "$rdir"/*.json "$rdir"/*@*@*.lock
control wait-dead-run vgshell-tui '      end_running_record "$file" "$stem" "$record_run" "wait=$record_key run=$record_run" || status=$?' '      return 1'
printf '%s\n' '{"key":"core/doctor","run":"14-1","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@14-1.running.json"
plain_run "$control_bin" wait --record core/doctor --run 14-1
check "the wait-dead-run mutant does not end a dead presenter" test "$plain_status" == 1
check "the wait-dead-run mutant writes no ended record" test ! -e "$rdir/core@doctor@14-1.ended.json"
rm -f -- "$rdir"/*.json "$rdir"/*@*@*.lock
control wait-no-recheck vgshell-tui $'    if [[ ! -e $ended && -e $file ]]; then\n      end_running_record' $'    if true; then\n      end_running_record'
recheck_under_key "$control_bin" 18-1 reap_ends 18-1
check "the wait-no-recheck mutant writes over the ended record reap wrote" test "$recheck_status:$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["endedAt"])' "$tmp/out")" != "0:2026-09-29T07:00:01.000Z"
rm -f -- "$rdir"/*.json "$rdir"/*@*@*.lock
control wait-kept-lock vgshell-tui $'  rm -f -- "$lock"\n' $'  :\n'
plain_run "$control_bin" wait --record core/doctor --run 15-1
check "the wait-kept-lock mutant leaves the run lock's name" test -e "$rdir/core@doctor@15-1.lock"
rm -f -- "$rdir"/*@*@*.lock
control reap-kept-lock vgshell-tui $'    rm -f -- "$record_dir/$stem@$run.lock"\n    printf \'reaped=' $'    :\n    printf \'reaped='
printf '%s\n' '{"key":"core/doctor","run":"16-1","state":"running","code":null,"startedAt":"2026-09-29T07:00:00.000Z","endedAt":null,"window":{"appId":"org.vgs.tui","title":"t"}}' >"$rdir/core@doctor@16-1.running.json"
: >"$rdir/core@doctor@16-1.lock"
plain_run "$control_bin" reap
check "the reap-kept-lock mutant leaves a reaped run's lock" test -e "$rdir/core@doctor@16-1.lock"
rm -f -- "$rdir"/*.json "$rdir"/*@*@*.lock
# Key-only matching: a wait that blocks on the key lock, as before run
# locks, stays blocked while a later run of the key holds it.
control wait-key-lock vgshell-tui '  lock="$record_dir/$stem@$record_run.lock"' '  lock="$record_dir/$stem.lock"'
b2b_live "$control_bin" 200-1 200-2
check "the wait-key-lock mutant stays blocked while a later run holds the key" test "$b2b_result" == blocked
rm -f -- "$rdir"/acme.tui@b2b*
# A gone run that exits 1, the code of every other refusal, is the failure
# the shell logged before.
control wait-gone-failed vgshell-tui 'wait_gone=3' 'wait_gone=1'
b2b_gone "$control_bin" 201-1 201-2
check "the wait-gone-failed mutant exits 1 for a run a later run removed" test "${b2b_result%%|*}" == 1
rm -f -- "$rdir"/acme.tui@b2b*
# The ssh verbs' controls: a window name tmux reads as a format, a new
# window left to the user's hook, an ssh failure the terminal closes on,
# a duplicate terminal despite an attached client, and global status changes.
control ssh-window-format vgshell-tui $'  window="${ssh_name//#/##}"\n  id=' $'  window="$ssh_name"\n  id='
ssh_session_calls "$control_bin" "$hostile" tmux yes
check "the ssh-window-format mutant hands tmux an undoubled #" test "$(ssh_window)" != "$window"
control ssh-unselected vgshell-tui '  tmux select-window -t "$id" >/dev/null || status=$?' '  :'
ssh_session_calls "$control_bin" attic-nas tmux yes
check "the ssh-unselected mutant selects no new window" test "$(grep -c '^select-window$' "$sshdir/tmux-calls")" == 0
control ssh-run-unheld vgshell-tui '    255|127) end_shown "$code" ;;' '    -) ;;'
ssh_run_prompt "$control_bin" 255
check "the ssh-run-unheld mutant shows no prompt for a failed ssh" test "$ssh_prompt" == none
control ssh-run-any-status vgshell-tui '    255|127) end_shown "$code" ;;' '    *) end_shown "$code" ;;'
ssh_run_prompt "$control_bin" 1
check "the ssh-run-any-status mutant shows the failed prompt for a remote status" test "$ssh_prompt" == failed
control ssh-start-stdout vgshell-tui '  setsid -w xdg-terminal-exec "$@" >/dev/null 2>&' '  setsid -w xdg-terminal-exec "$@" 2>&'
ssh_start "$control_bin" slow
check "the stdout control still confirms a successful terminal start" test "$ssh_start_status" == 0
check "control: inherited terminal stdout violates the empty launcher reply" test -s "$tmp/out"
control ssh-start-forked vgshell-tui '  setsid -w xdg-terminal-exec "$@" >/dev/null 2>&' '  setsid -f xdg-terminal-exec "$@" >/dev/null 2>&'
ssh_start "$control_bin" failing
check "the ssh-start-forked mutant reports a failed start as a start" test "$ssh_start_status" == 0
control ssh-start-named vgshell-tui $'  fi\n  rm -f -- "${errors:?}"\n  # A background' $'  fi\n  # A background'
check "the ssh-start-named mutant leaves its file when killed during the wait" test "$(ssh_killed "$control_bin")" == left
control ssh-start-unjudged vgshell-tui '  [[ $status == 0 ]] || exit 1' '  :'
ssh_start "$control_bin" failing
check "the ssh-start-unjudged mutant exits 0 on a failed start" test "$ssh_start_status" == 0
control ssh-ignore-attached vgshell-tui '    if [[ -n $clients ]]; then' '    if false; then'
ssh_launch_row "$control_bin" attic-nas yes 4711
check "control: ignoring an attached client opens a duplicate terminal" test "$ssh_reading:$ssh_reply" == '0 -w:'
control ssh-global-status vgshell-tui "set-option -t =tailnet status-right '#{window_name}'" "set-option -g status-right '#{window_name}'"
ssh_session_calls "$control_bin" attic-nas tmux no
check "control: a global option violates the new-session status contract" test "$ssh_calls" == "$unset_call|has-session|-t|=tailnet|$unset_call|new-session|-s|tailnet|-n|attic-nas|--|$control_bin|ssh-run|--|$host|;|set-option|-g|status-right|#{window_name}"
rows_done test-vgshell-tui
