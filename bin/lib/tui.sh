# shellcheck shell=bash
# bin/lib/tui.sh: the floating TUI presentation library. A script that
# bin/vgshell-tui runs sources it as `source "$VGS_TUI_LIB"`; bin/vgshell-tui
# sources it for its own colours. It defines functions and sets no shell
# option. Colours are the #rrggbb values `vgshell-tui present` exports from
# gum.env (VGS_TUI_ACCENT, VGS_TUI_SUCCESS, VGS_TUI_WARNING, VGS_TUI_DANGER,
# and gum's GUM_PAGER_HELP_FOREGROUND for the confirm's key help), each with
# an ANSI fallback when absent or empty.
#
# Every refusal prints one keyed line on stderr first:
# `vgs-tui: refused: <key>=<value>`. A function that refuses returns 2 for a
# missing terminal or a bad argument, 75 for a held lock, 1 otherwise.
#
# Every line the library draws outside the header's box, the question and
# its buttons included, starts at the box's content edge and wraps at
# spaces before the same edge on the right; vgs_tui_split passes a redrawn
# progress line as it is.
#
#   vgs_tui_header TITLE [LINE...]   the blank row, then a bordered box:
#                                    TITLE, then each LINE, wrapped to fit
#                                    the terminal
#   vgs_tui_clear                    clear the screen; the next block starts
#                                    on its first row, with no blank row
#   vgs_tui_text TEXT                paragraphs in the terminal's own colour,
#                                    wrapped at the content edges
#   vgs_tui_commands COMMAND...      a left-marked block, one blank marked row
#                                    between commands; wraps at spaces with
#                                    a continuation mark, never inside a word
#   vgs_tui_step TEXT                a bold accent line after the blank row
#   vgs_tui_success TEXT             a success line after the blank row
#   vgs_tui_warn TEXT                a warning line on stderr
#   vgs_tui_error TEXT               an error line on stderr
#   vgs_tui_cancelled TEXT           print TEXT and, when there is a terminal,
#                                    wait for one key to close
#   vgs_tui_confirm QUESTION [GUM_FLAG...]
#                                    gum confirm under a key help line in the
#                                    theme; yes under VGS_TUI_UNATTENDED=1
#   vgs_tui_choose|input|filter [GUM_ARG...]
#                                    gum choose, input or filter
#   vgs_tui_edit FILE [LINE]         VISUAL, then EDITOR, else a choice of
#                                    installed editors; the editor's status
#   vgs_tui_gum_env ARRAY            set ARRAY to NAME=VALUE for each exported
#                                    colour or bold variable gum reads, an empty
#                                    colour, gum's no colour, included, and TERM and
#                                    COLORTERM: the words a script that runs gum
#                                    under `env -i` hands gum, so it keeps the
#                                    presenter's colours and the terminal's
#                                    colour support
#   vgs_tui_sudo_session start|guard|end
#                                    one sudo authorization kept alive for this script,
#                                    joined by a nested run's session; guard only drops
#                                    the credential when the script ends
#   vgs_tui_lock NAME                hold $XDG_RUNTIME_DIR/vgs-tui-NAME.lock until exit
#   vgs_tui_log FILE [ARG...]        run this script again under script(1) into FILE,
#                                    keeping SGR colour and dropping terminal controls;
#                                    the run reads its unchanged output at
#                                    $VGS_TUI_TRANSCRIPT
#   vgs_tui_log --build-progress FULL_LOG FILE [ARG...]
#                                    Updates keeps the full log as above and compacts
#                                    makepkg function output on screen, naming FULL_LOG
#   vgs_tui_transcript [ARG...]      run this script again under script(1) with only
#                                    $VGS_TUI_TRANSCRIPT, unless the run already has one
#   vgs_tui_interval_open            mark where a command's output starts in the
#                                    transcript
#   vgs_tui_interval_cut FILE        write the output since the open mark into FILE;
#                                    1 with vgs_tui_unread naming why it could not
#   vgs_tui_forwarded COMMAND [ARG...]
#                                    run COMMAND, which keeps the terminal, so INT, HUP
#                                    and TERM sent to this shell alone reach it;
#                                    vgs_tui_forwarded_status is its status
#   vgs_tui_unrecorded COMMAND [ARG...]
#                                    run COMMAND, which can show a secret, on the
#                                    window's own terminal while script(1) stands
#                                    still, so no log or transcript gets a byte of
#                                    it; with no recorder, here; COMMAND's status
#   vgs_tui_logged FILE COMMAND [ARG...]
#                                    run COMMAND with its stderr added to FILE, so its
#                                    keyed causes reach the log and not the screen;
#                                    COMMAND's status
#   vgs_tui_logged_text FILE COMMAND [ARG...]
#                                    show the successful command's stdout as text
#   vgs_tui_split FILE KEY COMMAND [ARG...]
#                                    run COMMAND with stdout and stderr merged; append
#                                    lines that start with `KEY: ` to FILE, and show
#                                    every other line on stdout; COMMAND's status
#   vgs_tui_note FILE LINE           add LINE, a keyed cause, to the log FILE
#   vgs_tui_failed FILE LINE...      the blank row, an error line per LINE, then a
#                                    line naming FILE, the log that holds the
#                                    cause, with $HOME as ~
#   vgs_tui_refuse FILE STATUS KEY_LINE SENTENCE...
#                                    KEY_LINE to the log FILE, the SENTENCEs and the
#                                    log's name on the screen, as vgs_tui_failed;
#                                    returns STATUS
#   vgs_tui_columns                  the terminal's width in columns, 80 when it
#                                    reports none
#   vgs_tui_close_prompt CODE [MARKER] [OUTCOME]
#                                    the blank row, then `● Done.` for 0, no word
#                                    for 69, a refusal before anything ran,
#                                    `● Package tests failed.` for the package
#                                    outcome package-check-failed,
#                                    `● The task failed.` otherwise, and one key,
#                                    or MARKER's removal when given, on /dev/tty;
#                                    nothing for 130, a Ctrl-C, or with no terminal
#
# The blank row between blocks has one owner, _vgs_tui_gap. The window's
# mark, `ROW ROWS COLS` in the file VGS_TUI_MARK names, says a blank row
# stands above the cursor, left on ROW of a ROWS by COLS terminal under an
# answered question, the logo or a cleared screen's top. bin/vgshell-tui
# present makes the file, so every process of the window shares it.
# _vgs_tui_mark is its one writer. An opener, the header, a step, a
# success line, every question, the failure report and both closing
# prompts, asks the terminal where the cursor is: still at column 1 of ROW
# in the same size, it draws nothing; past column 1, two line feeds;
# anywhere else one. Then it empties the mark. Output that stays on screen
# moves the cursor, whichever program wrote it; gum, and an editor on the
# alternate screen, erase theirs. A line, text, a warning, an error,
# commands or a program's own, draws no blank row and leaves the mark.
# The opener draws the one row, asking nothing it can tell first, with no
# mark, with no terminal or a stream that is none, as a captured log, with
# a key already typed, which stays queued for the next question, after a
# resize, and in a window that skipped a query for a queued key or whose
# terminal did not answer: the mark then reads `silent`, and nothing in
# that window asks again. A key typed in the milliseconds the answer takes
# is read with the answer and dropped; the
# answer itself never reaches a later reader, unless it comes after 1 s.

# Character classes spelled out: a range such as [a-z] follows the collation
# of the user's locale, which the script under the presentation keeps.
_vgs_tui_hex='[0123456789abcdefABCDEF]'
_vgs_tui_lower='[abcdefghijklmnopqrstuvwxyz0123456789]'
_vgs_tui_upper='[ABCDEFGHIJKLMNOPQRSTUVWXYZ]'
# The style variables gum reads, each an unanchored alternation: its colour
# names, whose value is #rrggbb or empty, and its bold names, whose value
# is true, and the two native formatter path selectors. One rule for what
# bin/vgshell-tui present accepts from gum.env,
# beside its own VGS_TUI_ names, and for what vgs_tui_gum_env hands gum.
# Only styles: a GUM_ behaviour option from the session, such as
# GUM_CONFIRM_TIMEOUT, could answer a prompt for the user.
_vgs_tui_gum_colours="GUM_($_vgs_tui_upper|_)+_(FOREGROUND|BACKGROUND)|FOREGROUND|BACKGROUND|BORDER_FOREGROUND"
_vgs_tui_gum_bolds="GUM_($_vgs_tui_upper|_)+_BOLD"
_vgs_tui_gum_paths='GUM_FORMAT_THEME|GLAMOUR_STYLE'
_vgs_tui_gum_names="$_vgs_tui_gum_colours|$_vgs_tui_gum_bolds|$_vgs_tui_gum_paths"

# The SGR escape that selects colour HEX (#rrggbb) as the foreground, or the
# ANSI colour FALLBACK (30-37) when HEX is not one.
vgs_tui_sgr() { # HEX FALLBACK
  local hex="$1"
  if [[ $hex =~ ^#($_vgs_tui_hex$_vgs_tui_hex)($_vgs_tui_hex$_vgs_tui_hex)($_vgs_tui_hex$_vgs_tui_hex)$ ]]; then
    printf '\033[38;2;%d;%d;%dm' "0x${BASH_REMATCH[1]}" "0x${BASH_REMATCH[2]}" "0x${BASH_REMATCH[3]}"
  else
    printf '\033[%sm' "$2"
  fi
}

_vgs_tui_refuse() { # STATUS FIRST_LINE [ENGLISH...]
  local status="$1"
  printf 'vgs-tui: refused: %s\n' "$2" >&2
  shift 2
  [[ $# -gt 0 ]] && printf '%s\n' "$@" >&2
  return "$status"
}

# gum draws on the controlling terminal and reads the keyboard there, even
# when stdin carries a list and stdout is captured, so the terminal is
# /dev/tty. The device node exists without one, so only opening it tells.
_vgs_tui_has_terminal() { : 2>/dev/null <>/dev/tty; }
_vgs_tui_terminal() { # KEY
  _vgs_tui_has_terminal || _vgs_tui_refuse 2 "$1=no-terminal" "This task needs a terminal. Open it again from VGS."
}
# Prints `ROW COL ROWS COLS`, asked of /dev/tty; exits 3, asking nothing,
# while a key waits, or when the terminal has not answered within
# 1 s. It reads until the device attributes answer's final `c`, past a
# typed `c` and past a slow start, so the answers it is owed never reach a
# later reader, a closing prompt's key, sudo or pacman, and a typed `R`
# cannot end the read. The terminal's settings come back on every way out,
# a signal's included, which then ends the subshell by that signal.
_vgs_tui_digits='[0123456789]+'
_vgs_tui_attributes=$'\e''\[\?[0123456789;]*c$'
_vgs_tui_cursor() (
  local saved reply="" more size end left
  exec 2>/dev/null
  exec {tty}<>/dev/tty || exit 1
  saved="$(stty -g <&"$tty")" || exit 1
  trap 'stty "$saved" <&"$tty"; trap - INT; kill -INT "$BASHPID"' INT
  trap 'stty "$saved" <&"$tty"; trap - TERM; kill -TERM "$BASHPID"' TERM
  trap 'stty "$saved" <&"$tty"; trap - HUP; kill -HUP "$BASHPID"' HUP
  stty -echo -icanon <&"$tty" || exit 1
  # Only once the line discipline stops collecting a line does a key typed
  # without Enter count as waiting.
  if read -r -t 0 <&"$tty"; then stty "$saved" <&"$tty"; exit 3; fi
  printf '\033[6n\033[c' >&"$tty"
  end=$(( ${EPOCHREALTIME/[.,]/} + 1000000 ))
  until [[ $reply =~ $_vgs_tui_attributes ]]; do
    left=$(( end - ${EPOCHREALTIME/[.,]/} ))
    (( left > 0 )) || { stty "$saved" <&"$tty"; exit 3; }
    printf -v left '%d.%06d' $(( left / 1000000 )) $(( left % 1000000 ))
    more=""
    if IFS= read -r -d c -t "$left" more <&"$tty"; then reply+="${more}c"; else reply+="$more"; fi
  done
  stty "$saved" <&"$tty" || exit 1
  size="$(stty size <&"$tty")" || exit 1
  [[ $reply =~ \[($_vgs_tui_digits)\;($_vgs_tui_digits)R ]] || exit 1
  printf '%s %s %s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "$size"
)

# Writes the mark: `here`, the cursor's row once a free row is kept under
# it, `top`, the first row with no question to the terminal, `none`, or
# `silent`, which stays for the window's life.
# Index then reverse index scrolls the screen up one row when the cursor
# stands on the last, so output that follows always moves it.
_vgs_tui_mark() { # here|top|none|silent
  [[ -n ${VGS_TUI_MARK:-} ]] || return 0
  local at="" row col size held="" status=0
  { IFS= read -r held <"$VGS_TUI_MARK"; } 2>/dev/null || :
  [[ $held != silent ]] || return 0
  case "$1" in
    here)
      if { printf '\033D\033M' >/dev/tty; } 2>/dev/null; then
        at="$(_vgs_tui_cursor)" || status=$?
        case "$status" in
          0) read -r row col size <<<"$at"; at="$row $size" ;;
          3) at=silent ;;
          *) at="" ;;
        esac
      fi
      ;;
    top) at="$({ stty size </dev/tty; } 2>/dev/null)" && at="1 $at" ;;
    silent) at=silent ;;
  esac
  { printf '%s' "${at:+$at$'\n'}" >"$VGS_TUI_MARK"; } 2>/dev/null || :
}

# The opener's blank row, on stdout: see the header.
_vgs_tui_gap() {
  local mark="" at="" row col size status=1
  [[ -z ${VGS_TUI_MARK:-} ]] || { IFS= read -r mark <"$VGS_TUI_MARK"; } 2>/dev/null || :
  if [[ $mark =~ ^$_vgs_tui_digits\ $_vgs_tui_digits\ $_vgs_tui_digits$ && -t 1 ]]; then
    status=0; at="$(_vgs_tui_cursor)" || status=$?
  fi
  if [[ $status == 0 ]]; then
    read -r row col size <<<"$at"
    if [[ $col != 1 ]]; then printf '\n\n'
    elif [[ "$row $size" != "$mark" ]]; then printf '\n'
    fi
  else
    printf '\n'
  fi
  if [[ $status == 3 ]]; then _vgs_tui_mark silent; else _vgs_tui_mark none; fi
}

# The header's content edge: its border and left padding, in columns. Every
# line the library draws outside the box starts there and ends that far
# from the right edge, so text and the question's buttons line up with the
# text inside the box.
_vgs_tui_edge=3
_vgs_tui_sgr_rule=$'\e''\[[0123456789;:]*m'

# The width a line has between the content edges, 1 at least.
_vgs_tui_width() {
  local width=$(( $(vgs_tui_columns) - 2 * _vgs_tui_edge ))
  (( width > 0 )) || width=1
  printf '%s\n' "$width"
}

_vgs_tui_visible() { # VAR TEXT: TEXT's columns, its SGR escapes taking none
  local -n _vgs_tui_count="$1"
  local text="$2"
  while [[ $text =~ $_vgs_tui_sgr_rule ]]; do text="${text/"${BASH_REMATCH[0]}"/}"; done
  _vgs_tui_count=${#text}
}

# ARRAY gets TEXT's lines broken to WIDTH columns at the last space that
# fits. The spaces at a break are dropped, so no continuation starts with
# one. Prose lines start at the content edge. MODE commands keeps leading
# spaces and whole words, and MODE output keeps leading spaces. A word wider
# than WIDTH in other modes breaks after the last slash in the row, so a path's file name stays
# whole, when the part after that slash, to the next slash or the word's
# end, fits a row; otherwise at WIDTH.
# _vgs_tui_wrapped records which rows continue a width break.
_vgs_tui_lines() { # ARRAY WIDTH TEXT [MODE]
  local -n _vgs_tui_out="$1"
  local width="$2" text="$3" line rest lead word gap cur cur_n word_n started wrapped more=1
  local piece tail tail_n next_n
  _vgs_tui_out=()
  _vgs_tui_wrapped=()
  while (( more )); do
    line="${text%%$'\n'*}"
    if [[ $text == *$'\n'* ]]; then text="${text#*$'\n'}"; else more=0; fi
    lead="${line%%[!$' \t']*}"
    rest="${line#"$lead"}"
    [[ ${4:-text} != text ]] || lead=""
    cur="$lead" cur_n=${#lead} started="" gap="" wrapped=0
    while [[ -n $rest ]]; do
      word="${rest%% *}"
      rest="${rest#"$word"}"
      _vgs_tui_visible word_n "$word"
      if [[ -n $started ]] && (( cur_n + ${#gap} + word_n <= width )); then
        cur+="$gap$word" cur_n=$(( cur_n + ${#gap} + word_n ))
      else
        if [[ -n $started ]]; then _vgs_tui_wrapped+=("$wrapped"); wrapped=1; fi
        if [[ -n $started ]]; then _vgs_tui_out+=("$cur"); cur="" cur_n=0; fi
        piece=""
        while [[ ${4:-text} != commands ]] && (( cur_n + word_n > width )); do
          if [[ $word =~ ^$_vgs_tui_sgr_rule ]]; then
            cur+="${BASH_REMATCH[0]}" piece+="${BASH_REMATCH[0]}" word="${word#"${BASH_REMATCH[0]}"}"
          elif (( cur_n == width )); then
            tail="${piece##*/}"
            _vgs_tui_visible tail_n "$tail"
            _vgs_tui_visible next_n "${word%%/*}"
            if [[ $piece == */* ]] && (( next_n > 0 && tail_n + next_n <= width )); then
              cur="${cur%"$tail"}" word="$tail$word" word_n=$(( word_n + tail_n ))
            fi
            _vgs_tui_out+=("$cur"); cur="" cur_n=0 piece=""
            _vgs_tui_wrapped+=("$wrapped"); wrapped=1
          else
            cur+="${word:0:1}" piece+="${word:0:1}" word="${word:1}" cur_n=$(( cur_n + 1 )) word_n=$(( word_n - 1 ))
          fi
        done
        cur+="$word" cur_n=$(( cur_n + word_n ))
      fi
      started=1
      gap="${rest%%[! ]*}"
      rest="${rest#"$gap"}"
    done
    _vgs_tui_out+=("$cur")
    _vgs_tui_wrapped+=("$wrapped")
  done
}

# Each line of TEXT, wrapped to WIDTH or the terminal's, at the content
# edge in the SGR escape; an empty line has no indent.
_vgs_tui_print() { # SGR TEXT [WIDTH] [MODE]
  local lines=() line pad blank=""
  _vgs_tui_lines lines "${3:-$(_vgs_tui_width)}" "$2" "${4:-text}"
  for line in "${lines[@]}"; do
    if [[ -z $line && ${4:-text} == text ]]; then blank=1; continue; fi
    if [[ -n $blank ]]; then printf '\n'; blank=""; fi
    printf -v pad '%*s' "$(( ${#line} > 0 ? _vgs_tui_edge : 0 ))" ''
    if [[ -n $1 ]]; then printf '%s%s%s\033[0m\n' "$pad" "$1" "$line"; else printf '%s%s\n' "$pad" "$line"; fi
  done
}

# gum sizes the box to its longest line, and the terminal wraps a row wider
# than itself, which breaks the border on every row. A line that does not fit
# beside the border and padding, 6 columns, gives the box the terminal's
# width: gum 2.0.2 counts the border and padding inside --width and wraps the
# lines at word boundaries within it. A box that fits keeps its own width.
vgs_tui_header() { # TITLE [PARAGRAPH...]
  local columns line title title_line width=() body=()
  columns="$(vgs_tui_columns)"
  title_line="$1"
  shift
  for line; do
    line="${line#"${line%%[!$' \t']*}"}"
    [[ -n $line ]] || continue
    (( ${#body[@]} == 0 )) || body+=("")
    body+=("$line")
  done
  for line in "$title_line" "${body[@]}"; do
    if (( ${#line} + 6 > columns )); then width=(--width "$columns"); break; fi
  done
  printf -v title '\033[1m%s\033[0m' "$title_line"
  _vgs_tui_gap
  gum style --border normal --padding "1 2" "${width[@]}" -- "$title" "${body[@]}"
}

vgs_tui_clear() { printf '\033[H\033[2J'; _vgs_tui_text_seen=""; _vgs_tui_mark top; }

_vgs_tui_text_seen=""
vgs_tui_text() { # TEXT
  local text="$*"
  [[ -n ${text//[$' \t\n']/} ]] || return 0
  [[ -z $_vgs_tui_text_seen ]] || _vgs_tui_gap
  _vgs_tui_text_seen=1
  _vgs_tui_print "" "$text"
}

vgs_tui_commands() { # COMMAND...
  local lines=() command line i width first=1 continued pad
  width=$(( $(_vgs_tui_width) - 4 ))
  (( width > 0 )) || width=1
  printf -v pad '%*s' "$_vgs_tui_edge" ''
  for command; do
    (( first )) || printf '%s│\n' "$pad"
    first=0 continued=""
    _vgs_tui_lines lines "$width" "$command" commands
    for i in "${!lines[@]}"; do
      line="${lines[i]}" continued=""
      [[ ${_vgs_tui_wrapped[i]} == 1 ]] && continued='↳ '
      printf '%s│ %s%s\n' "$pad" "$continued" "$line"
    done
  done
}

vgs_tui_step() { # TEXT
  _vgs_tui_gap
  _vgs_tui_print "$(vgs_tui_sgr "${VGS_TUI_ACCENT:-}" 32)"$'\033[1m' "$*"
}

vgs_tui_success() { # TEXT
  _vgs_tui_gap
  _vgs_tui_print "$(vgs_tui_sgr "${VGS_TUI_SUCCESS:-}" 32)" "$*"
}

vgs_tui_warn() { # TEXT
  _vgs_tui_print "$(vgs_tui_sgr "${VGS_TUI_WARNING:-}" 33)" "$*" >&2
}

vgs_tui_error() { # TEXT
  _vgs_tui_print "$(vgs_tui_sgr "${VGS_TUI_DANGER:-}" 31)" "$*" >&2
}

vgs_tui_cancelled() { # TEXT
  vgs_tui_text "$*"
  _vgs_tui_has_terminal || return 0
  _vgs_tui_drain_terminal
  _vgs_tui_gap >/dev/tty
  printf '%*s%s● \033[0mPress any key to close.' "$_vgs_tui_edge" '' "$(vgs_tui_sgr "${VGS_TUI_ACCENT:-}" 36)" >/dev/tty
  read -rsn 1 _ </dev/tty || return 0
  printf '\n' >/dev/tty
}

# Answers yes without asking under VGS_TUI_UNATTENDED=1 and prints the
# question with that answer. Otherwise gum asks; its status is the answer:
# 0 yes, 1 no, 130 cancelled.
#
# gum 2.0.2 draws its own key help in fixed greys no GUM_ variable themes,
# under 4.5 to 1 on a dark background, so gum's is off. The key help goes
# in gum's prompt instead, one blank line under the question, so it sits
# above the Yes and No row it explains, in the gum target's help colour,
# GUM_PAGER_HELP_FOREGROUND, or the terminal's own text colour without one.
# gum erases its whole view, prompt included, once the question is
# answered, and nothing gum draws can go below the buttons: its first write
# erases the screen from the cursor down.
vgs_tui_confirm() { # QUESTION [GUM_FLAG...]
  local question="$1" flag previous="" yes=Yes no=No help lines=() margin
  shift
  if [[ ${VGS_TUI_UNATTENDED:-} == 1 ]]; then
    _vgs_tui_gap
    _vgs_tui_print "" "$question Yes (automatic answer)."
    return 0
  fi
  for flag; do
    case "$previous" in --affirmative) yes="$flag" ;; --negative) no="$flag" ;; esac
    case "$flag" in --affirmative=*) yes="${flag#*=}" ;; --negative=*) no="${flag#*=}" ;; esac
    previous="$flag"
  done
  printf -v help '\033[22m%s←→ choose • Enter confirm • y %s • n %s\033[0m' \
    "$(vgs_tui_sgr "${GUM_PAGER_HELP_FOREGROUND:-}" 39)" "$yes" "$no"
  # gum 2.0.2 cuts a question wider than the terminal at its last column,
  # so wrap it to the content edges.
  _vgs_tui_lines lines "$(_vgs_tui_width)" "$question"
  printf -v question '%s\n' "${lines[@]}"
  margin="0 0 0 $_vgs_tui_edge"
  # gum 2.0.2 accepts these margin keys though `gum confirm --help` omits
  # them. The same left margin on both buttons puts Yes at the edge and
  # keeps No that far from it.
  GUM_CONFIRM_SHOW_HELP=false _vgs_tui_ask confirm --prompt.margin "$margin" --selected.margin "$margin" --unselected.margin "$margin" "$@" -- "$question"$'\n'"$help"
}

# Every question: the blank row, gum KIND, then the mark, keeping gum's
# status. gum 2.0.2 erases an answered question but the blank row above it
# and leaves the cursor under that row, filter's alternate screen
# included.
_vgs_tui_ask() { # KIND [GUM_ARG...]
  local kind="$1" answer=0
  _vgs_tui_terminal "$kind" || return
  _vgs_tui_gap >&2
  gum "$@" || answer=$?
  _vgs_tui_mark here
  return "$answer"
}
# gum's --padding moves the header, cursor, items and key help together.
vgs_tui_choose() { _vgs_tui_ask choose --padding "0 0 0 $_vgs_tui_edge" "$@"; }
vgs_tui_input() { _vgs_tui_ask input --padding "0 0 0 $_vgs_tui_edge" "$@"; }
vgs_tui_filter() { _vgs_tui_ask filter --padding "0 0 0 $_vgs_tui_edge" "$@"; }

_vgs_tui_editor_takes_line() { # EDITOR_ARGV0
  # These terminal editors accept +LINE before the path.
  case "${1##*/}" in
    vi|vim|nvim|nano|emacs|emacsclient|micro|kak|ne|joe|mg) return 0 ;;
    *) return 1 ;;
  esac
}

# Editor variables are argv words, never shell code. VS Code's --wait (-w)
# waits for the file to close (src/vs/platform/environment/node/argv.ts),
# so omit it for the graphical launch: the floating terminal closes once
# the launcher returns, while launch errors keep their stderr and status.
vgs_tui_edit() { # FILE [LINE]
  local file="$1" selected="${VISUAL:-${EDITOR:-}}" name word
  local editor=() installed=() launch=()
  if [[ -z $selected ]]; then
    for name in nvim vim nano micro hx vi code codium code-insiders vscodium gvim; do
      command -v "$name" >/dev/null 2>&1 && installed+=("$name")
    done
    if [[ ${#installed[@]} == 0 ]]; then
      _vgs_tui_refuse 1 "editor=missing" "VGS cannot find a text editor. Install one, then open the file again."
      return
    fi
    selected="$(vgs_tui_choose --header "Choose an editor" -- "${installed[@]}")" || return
  fi
  read -r -a editor <<<"$selected"
  [[ ${#editor[@]} -gt 0 ]] || { _vgs_tui_refuse 2 "editor=empty" "The setting VISUAL or EDITOR of your terminal is empty. Enter the name of a text editor in it, then open the file again."; return; }
  name="${editor[0]##*/}"
  for word in "${editor[@]:1}"; do
    case "$name:$word" in
      code:--wait|code:-w|codium:--wait|codium:-w|code-insiders:--wait|code-insiders:-w|vscodium:--wait|vscodium:-w) ;;
      *) launch+=("$word") ;;
    esac
  done
  if [[ -n ${2:-} ]] && _vgs_tui_editor_takes_line "${editor[0]}"; then launch+=("+$2"); fi
  "${editor[0]}" "${launch[@]}" "$file"
}

vgs_tui_gum_env() { # ARRAY
  local -n _vgs_tui_words="$1"
  local name
  _vgs_tui_words=()
  while IFS= read -r name; do
    if [[ $name =~ ^($_vgs_tui_gum_names|TERM|COLORTERM)$ ]]; then _vgs_tui_words+=("$name=${!name}"); fi
  done < <(compgen -e)
}

_vgs_tui_keepalive_pid=""
_vgs_tui_lock_fd=""
_vgs_tui_sudo_joined=""

# start drops any cached sudo credential, asks for the password once through
# `sudo /usr/bin/true` (sudo -v would prompt under a passwordless rule too)
# and keeps the credential fresh with `sudo -n /usr/bin/true` every 60 s
# while this script's process lives. It exports VGS_TUI_SUDO_SESSION, this
# process's pid, to every command the script runs. From then on EXIT, HUP,
# INT and TERM end the session: those traps replace any the caller set
# before. end stops the keepalive, clears those traps, drops the credential
# and unexports the pid.
#
# A start in a process whose VGS_TUI_SUDO_SESSION names a live process joins
# that session: it drops nothing, starts no keepalive and sets no trap, and
# its `sudo /usr/bin/true` answers from the owner's credential, asking only
# when it lapsed; its end drops nothing. The Updates pipeline runs
# `vgshell pkg run upgrade` inside its own session, and that run's end would
# otherwise revoke the credential the pipeline's later steps use. A pid that
# names no live process, as a command a step started that outlives the
# owner carries, starts a session of its own.
#
# guard asks for nothing and keeps nothing alive: it sets the traps start
# sets, so a credential a later command caches is dropped however the
# script ends, and end drops it and clears them. The Updates pipeline
# guards its AUR steps, which run after its session ends and whose helper
# asks sudo for itself. A script guards only while it holds no session.
vgs_tui_sudo_session() { # start|guard|end
  case "${1:-}" in
    start)
      local outer="${VGS_TUI_SUDO_SESSION:-}"
      if [[ $outer =~ ^[123456789][0123456789]*$ ]] && kill -0 "$outer" 2>/dev/null; then
        sudo /usr/bin/true || _vgs_tui_refuse 1 "sudo=not-authorized" "VGS cannot get permission to change the system. Try the action again and approve the password request." || return
        _vgs_tui_sudo_joined=1
        return 0
      fi
      sudo -k || _vgs_tui_refuse 1 "sudo=reset-failed" "VGS cannot clear sudo's saved permission. Close this task and check the sudo error above." || return
      sudo /usr/bin/true || _vgs_tui_refuse 1 "sudo=not-authorized" "VGS cannot get permission to change the system. Try the action again and approve the password request." || return
      local owner=$$
      (
        [[ -z $_vgs_tui_lock_fd ]] || exec {_vgs_tui_lock_fd}>&-
        sleeper=""
        trap '[[ -z $sleeper ]] || kill "$sleeper" 2>/dev/null; exit 0' TERM
        while :; do
          sleep 60 &
          sleeper=$!
          wait "$sleeper"
          kill -0 "$owner" 2>/dev/null || exit 0
          sudo -n /usr/bin/true 2>/dev/null || exit 0
        done
      ) </dev/null &
      _vgs_tui_keepalive_pid=$!
      export VGS_TUI_SUDO_SESSION=$$
      _vgs_tui_sudo_traps
      ;;
    guard) _vgs_tui_sudo_traps ;;
    end)
      if [[ -n $_vgs_tui_sudo_joined ]]; then
        _vgs_tui_sudo_joined=""
        return 0
      fi
      unset VGS_TUI_SUDO_SESSION
      # The keepalive may have exited already, when sudo -n refused.
      if [[ -n $_vgs_tui_keepalive_pid ]]; then
        kill "$_vgs_tui_keepalive_pid" 2>/dev/null || :
        wait "$_vgs_tui_keepalive_pid" 2>/dev/null || :
        _vgs_tui_keepalive_pid=""
      fi
      trap - EXIT HUP INT TERM
      sudo -k || _vgs_tui_refuse 1 "sudo=revoke-failed" "VGS cannot clear sudo's saved permission. End your session before leaving this computer."
      ;;
    *) _vgs_tui_refuse 2 "sudo-session=${1:-missing}" "VGS cannot read this task's permission request. Close this task and report the details above." ;;
  esac
}

# EXIT ends the session; HUP, INT and TERM exit with 128 plus the signal's
# number, which runs EXIT.
_vgs_tui_sudo_traps() {
  trap 'vgs_tui_sudo_session end' EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
}

# NAME is lower case letters, digits and dashes. The lock is held on a
# descriptor until this process exits; a second holder is refused busy.
# Call vgs_tui_log first: its script(1) run would inherit the descriptor
# and hold the lock against the script it runs.
vgs_tui_lock() { # NAME
  local name="${1:-}" path status=0
  [[ $name =~ ^$_vgs_tui_lower($_vgs_tui_lower|-)*$ ]] || _vgs_tui_refuse 2 "lock-name=$name" "VGS cannot identify this task. Close it and report the details above." || return
  path="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/vgs-tui-$name.lock"
  { exec {_vgs_tui_lock_fd}>>"$path"; } 2>/dev/null || _vgs_tui_refuse 1 "lock=$name reason=open path=$path" "VGS cannot save this task's running state. Check access to $path, then try again." || return
  flock -n -E 75 "$_vgs_tui_lock_fd" || status=$?
  case "$status" in
    0) ;;
    75)
      local message="This task is already running. Finish or close its other window first."
      if [[ $name == updates ]]; then
        local record stamp
        for record in "${path%/*}/vgshell/tui/core@auto-update@"*.running.json; do
          [[ -f $record && ! -e ${record%.running.json}.ended.json ]] || continue
          if stamp="$(node -e '
            const record = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
            if (record.key !== "core/auto-update" || record.state !== "running") process.exit(1);
            process.stdout.write(new Date(record.startedAt).toLocaleString());
          ' "$record" 2>/dev/null)"; then
            message="Auto update has been running since $stamp. Its result will appear in Updates when it ends."
          fi
        done
      fi
      _vgs_tui_refuse 75 "lock=$name reason=busy" "$message"
      ;;
    *) _vgs_tui_refuse 1 "lock=$name reason=flock-failed path=$path" "VGS cannot check whether this task is already running. Close it and try again." ;;
  esac
}

# Drops controls that gum writes around prompts while keeping SGR colour.
_vgs_tui_log_clean() {
  LC_ALL=C sed -u -E \
    -e $'s/\e\\][^\a\e]*(\a|\e\\\\)//g' \
    -e $'s/\e\\[[0-9;:]*[<=>?][0-?]*[ -/]*[@-~]//g' \
    -e $'s/\e\\[[0-9;:]*[ -/]+[@-~]//g' \
    -e $'s/\e\\[[0-9;:]*[@-ln-~]//g' \
    -e $'s/\e[ -/]*[0-Z\\\\^-~]//g' \
    -e $'s/\r+$//' \
    -e $'s/^.*\r//'
}

# Runs this script again, with ARGs, under script(1) logging clean text to
# FILE, so the terminal shows the run and FILE keeps a copy, and exits with
# that run's status; inside the run it returns at once. script(1) hands the
# command line to $SHELL, so SHELL is bash there, which reads the %q quoting.
# script(1) also logs its output unchanged, every byte the run's terminal
# received in order, to a private file in the runtime directory that the
# run finds at $VGS_TUI_TRANSCRIPT; vgs_tui_interval_cut cuts a command's
# output from it. -f flushes each write to both logs. The file is removed
# when this process exits, which a hangup or TERM makes it do; these
# traps replace the caller's.
_vgs_tui_transcript="" _vgs_tui_cooked=""
vgs_tui_log() { # [--build-progress FULL_LOG] FILE [ARG...]
  [[ ${VGS_TUI_LOGGED:-} == 1 ]] && return 0
  local _vgs_tui_build_log=""
  if [[ ${1:-} == --build-progress ]]; then
    [[ -n ${2:-} ]] || _vgs_tui_refuse 2 "log=build-path-missing" "VGS has no source-build log path." || return
    _vgs_tui_build_log="$2"
    shift 2
  fi
  local file="${1:-}" fd
  [[ -n $file ]] || _vgs_tui_refuse 2 "log=missing" "VGS has no log file for this task. Close it and report the details above." || return
  shift
  exec {fd}>"$file" || _vgs_tui_refuse 1 "log=$file reason=open-failed" "VGS cannot write the task log. Check access to $file, then try again." || return
  _vgs_tui_rerun "$fd" "$@"
}

# This is display only, after script(1) recorded the original PTY bytes.
# makepkg's English function markers delimit noisy source output. Complete
# questions and status lines pass; an unterminated prompt passes after an
# idle read, so sudo and a PKGBUILD's own question remain answerable. The
# command itself still has its terminal on all three standard descriptors.
_vgs_tui_build_display() { # FULL_LOG
  node -e '
const fs = require("node:fs"), path = require("node:path");
const [log, osc, loader] = process.argv.slice(1);
const { transcriptLines } = require(loader).load(path.resolve(path.dirname(loader), "../../shell/Core/PackageReview.js"));
let pending = Buffer.alloc(0), quiet = false, forward = false, visible = true, idle;
const ended = new RegExp("\\x1b\\]" + osc + ";vgs-step;[^;\\x07]+;end\\x07");
function write(data) {
    if (!visible) return;
    if (typeof data === "string") data = Buffer.from(data);
    try {
        while (data.length) data = data.subarray(fs.writeSync(1, data));
    } catch (error) {
        if (!["EIO", "EPIPE"].includes(error.code)) throw error;
        // Keep draining after a window closes, so the recorder can finish.
        visible = false;
    }
}
function line(data) {
    const text = data.toString("utf8");
    if (ended.test(text)) quiet = false;
    const plain = transcriptLines(text).join("\n").trim();
    const phase = /^==> Starting (prepare|pkgver|build|check|package(?:_[A-Za-z0-9@_.+-]+)?)\(\)\.\.\.$/.exec(plain);
    if (phase !== null) {
        quiet = true;
        write("Building from source (" + phase[1] + "). Full log: " + log + "\r\n");
    } else {
        if (plain.startsWith("==>")) quiet = false;
        const question = plain.startsWith("::") || /\[[Yy]\/[Nn]\]|[?:]$/.test(plain) || /password/i.test(plain);
        if (!quiet || question || forward) write(data);
    }
    forward = false;
}
function flush() {
    if (ended.test(pending.toString("utf8"))) quiet = false;
    write(pending);
    pending = Buffer.alloc(0);
    forward = true;
}
// No stream encoding: recognition alone decodes text; forwarding keeps bytes.
// Node stream data events deliver Buffers, and writeSync returns bytes written
// (nodejs.org/api/stream.html#event-data, nodejs.org/api/fs.html#fswritesyncfd-buffer-offset-length-position).
process.stdin.on("data", data => {
    clearTimeout(idle);
    pending = Buffer.concat([pending, data]);
    let end;
    while ((end = pending.indexOf(10)) !== -1) {
        line(pending.subarray(0, end + 1));
        pending = pending.subarray(end + 1);
    }
    if (pending.length >= 65536) flush();
    // An unterminated password or PKGBUILD question must remain answerable.
    if (pending.length) idle = setTimeout(flush, 100);
});
process.stdin.on("end", () => { clearTimeout(idle); write(pending); });
process.stdin.on("error", error => { throw error; });
' "$1" "$_vgs_tui_mark_osc" "${BASH_SOURCE[0]%/*}/qml-library.js"
}

# vgs_tui_log's run without its clean log, for a script that only cuts
# intervals: a run that already has a transcript, as a script vgs_tui_log
# started hands its commands, returns at once and cuts from that one.
vgs_tui_transcript() { # [ARG...]
  [[ -n ${VGS_TUI_TRANSCRIPT:-} && -f $VGS_TUI_TRANSCRIPT ]] && return 0
  _vgs_tui_rerun "" "$@"
}

# Runs COMMAND, which keeps this terminal, so that INT, HUP and TERM sent
# to this shell alone, not to the terminal's group, reach it: a foreground
# child would hold a trapped signal until it ended. COMMAND runs in the
# background. Without job control an asynchronous command reads /dev/null
# and ignores INT and QUIT, so the subshell restores both (bash
# setup_async_signals keeps their original dispositions for trap) and keeps
# the terminal on stdin. A trapped signal ends wait early, so wait again
# until COMMAND is reaped. vgs_tui_forwarded_status is COMMAND's status, or
# 128 plus the number of the last signal passed on: script(1) stops waiting
# for its child once a termination signal arrives (util-linux 2.42
# lib/pty-session.c ul_pty_proxy_master, term-utils/script.c main), so its
# own status no longer says how the command ended. The three signals are at
# their default handling afterwards; a caller that traps one sets it again.
# USR1 is vgs_tui_unrecorded's request, served between waits; a signal that
# comes meanwhile reaches the request's command too.
vgs_tui_forwarded() { # COMMAND [ARG...]
  local _vgs_tui_child="" _vgs_tui_beside="" _vgs_tui_asked="" _vgs_tui_pending="" _vgs_tui_last="" _vgs_tui_signal
  for _vgs_tui_signal in INT HUP TERM; do
    # shellcheck disable=SC2064 # each trap names its own signal now
    trap "_vgs_tui_pending=1 _vgs_tui_last=$_vgs_tui_signal; [[ -z \$_vgs_tui_beside ]] || kill -s $_vgs_tui_signal \"\$_vgs_tui_beside\" 2>/dev/null || :; [[ -z \$_vgs_tui_child ]] || kill -s $_vgs_tui_signal \"\$_vgs_tui_child\" 2>/dev/null || :" "$_vgs_tui_signal"
  done
  trap '_vgs_tui_pending=1 _vgs_tui_asked=1' USR1
  ( trap - INT QUIT; exec "$@" ) <&0 &
  _vgs_tui_child=$!
  while :; do
    _vgs_tui_pending="" vgs_tui_forwarded_status=0
    wait "$_vgs_tui_child" || vgs_tui_forwarded_status=$?
    if [[ -n $_vgs_tui_asked ]]; then
      _vgs_tui_asked=""
      _vgs_tui_serve
      continue
    fi
    [[ -n $_vgs_tui_pending ]] || break
  done
  trap - INT HUP TERM USR1
  [[ -z $_vgs_tui_last ]] || vgs_tui_forwarded_status=$((128 + $(kill -l "$_vgs_tui_last")))
}

# script(1) records every byte its terminal gets, and has no pause. So a
# command that can show a secret, such as a sign-in that echoes a pasted
# code, runs under the process that started script(1), on the terminal
# script(1) itself was given. VGS_TUI_RECORDER is that process and the file
# its request goes in, `PID FILE`. The process number is used only while it
# names an ancestor, which is alive and so is no other process. It is
# BASHPID on both sides: Updates calls vgs_tui_log in a subshell, where $$
# is still the script's first shell, which has no USR1 trap and would die.
_vgs_tui_recorder_pid="" _vgs_tui_recorder_file=""
_vgs_tui_recorder() {
  local at=$BASHPID line
  read -r _vgs_tui_recorder_pid _vgs_tui_recorder_file <<<"${VGS_TUI_RECORDER:-}"
  [[ $_vgs_tui_recorder_pid =~ ^$_vgs_tui_digits$ && -n $_vgs_tui_recorder_file ]] || return 1
  while (( at > 1 )); do
    # proc_pid_stat(5): the parent is the second field after the name.
    { IFS= read -r line <"/proc/$at/stat"; } 2>/dev/null || return 1
    read -r _ at _ <<<"${line##*) }"
    (( at != _vgs_tui_recorder_pid )) || return 0
  done
  return 1
}

# Under a recorder, COMMAND starts in the environment and directory of the
# process that started it. When this cannot reach that process it runs
# nothing, since the output would be recorded. An update that installs this
# file reaches that, as the file before it started the recorder. The answer
# comes through a FIFO this shell holds open both ways, so neither side
# waits for the other to open it.
vgs_tui_unrecorded() { # COMMAND [ARG...]
  local status=1 fd
  if [[ -z ${VGS_TUI_RECORDER:-}${VGS_TUI_TRANSCRIPT:-} ]]; then "$@" || return; return 0; fi
  _vgs_tui_recorder || _vgs_tui_refuse 1 "unrecorded=recorder-unreachable" "VGS cannot sign you in during this update. Finish this update, then start it again to sign in." || return
  # The terminal answers once it has drawn what came before, so none of it
  # is held back while script(1) stands still.
  [[ -z ${VGS_TUI_MARK:-} ]] || _vgs_tui_cursor >/dev/null || :
  ( umask 077
    rm -f -- "${_vgs_tui_recorder_file:?}.status"
    mkfifo -- "$_vgs_tui_recorder_file.status" && printf '%s\0' "$@" >"$_vgs_tui_recorder_file" ) ||
    _vgs_tui_refuse 1 "unrecorded=request-failed" "VGS cannot start this step. Check free space and access to your temporary folder, then try again." || return
  exec {fd}<>"$_vgs_tui_recorder_file.status"
  if kill -s USR1 "$_vgs_tui_recorder_pid"; then IFS= read -r status <&"$fd"; fi
  exec {fd}>&-
  rm -f -- "${_vgs_tui_recorder_file:?}" "${_vgs_tui_recorder_file:?}.status"
  return "$status"
}

# Answers one request, for vgs_tui_forwarded, whose script(1) child it
# stops. The command starts only once the kernel shows that child stopped:
# a running one would take the keys typed for the command and record their
# echo. A command that must end alone on a Ctrl-C starts a job of its own,
# as pkg-review.sh's sign-in does. script(1) gets WINCH since a resize
# meanwhile went to that job alone.
# Keys the command left unread, such as a code pasted twice, would reach
# script(1) and be recorded, so they are discarded first, however the
# command ended. Only after the return to raw mode, where the kernel also
# gives out a line no Enter ended. dd takes what the terminal holds and
# stops at the first empty read; read would turn Ctrl-C's signal back on.
# A paste that arrives once script(1) runs again is ordinary typing to it.
_vgs_tui_serve() {
  local words=() raw line status=1
  mapfile -d '' -t words 2>/dev/null <"$_vgs_tui_recorder_file" || :
  if [[ ${#words[@]} -gt 0 && -n $_vgs_tui_cooked ]] && raw="$(stty -g </dev/tty 2>/dev/null)"; then
    kill -s STOP "$_vgs_tui_child" 2>/dev/null || :
    while { IFS= read -r line <"/proc/$_vgs_tui_child/stat"; } 2>/dev/null; do
      case "${line##*) }" in
        T*)
          stty "$_vgs_tui_cooked" </dev/tty || break
          ( trap - INT QUIT; exec "${words[@]}" ) </dev/tty >/dev/tty 2>&1 &
          _vgs_tui_beside=$!
          while :; do
            _vgs_tui_pending="" status=0
            wait "$_vgs_tui_beside" || status=$?
            [[ -n $_vgs_tui_pending ]] || break
          done
          _vgs_tui_beside=""
          stty "$raw" </dev/tty || :
          dd if=/dev/tty of=/dev/null iflag=nonblock status=none 2>/dev/null || :
          break
          ;;
        [ZX]*) break ;;
      esac
    done
    kill -s WINCH "$_vgs_tui_child" 2>/dev/null || :
    kill -s CONT "$_vgs_tui_child" 2>/dev/null || :
  fi
  [[ ! -p $_vgs_tui_recorder_file.status ]] || printf '%s\n' "$status" 1<>"$_vgs_tui_recorder_file.status"
}

# Runs this script again under script(1), through vgs_tui_forwarded, and
# exits with its status, or 1 when the build display fails.
_vgs_tui_rerun() { # LOG_FD [ARG...]
  local fd="$1" cmd status=0 display_fd="" display_pid="" clean_fd="" clean_pid="" run
  shift
  cmd="$(printf '%q ' "$BASH" "$0" "$@")"
  _vgs_tui_transcript="$(mktemp -p "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" vgs-tui-transcript.XXXXXXXX)" ||
    _vgs_tui_refuse 1 "transcript=unmade" "VGS cannot save this task's output. Check free space and access to your temporary folder, then try again." || return
  trap 'rm -f -- "${_vgs_tui_transcript:?}" "${_vgs_tui_transcript:?}.request" "${_vgs_tui_transcript:?}.request.status"' EXIT
  trap 'exit 129' HUP
  trap 'exit 143' TERM
  if [[ -n ${_vgs_tui_build_log:-} ]]; then
    exec {display_fd}>&1
    exec > >(_vgs_tui_build_display "$_vgs_tui_build_log" >&"$display_fd")
    display_pid=$!
  fi
  run=(env)
  if [[ -n $fd ]]; then
    exec {clean_fd}> >(_vgs_tui_log_clean >&"$fd")
    clean_pid=$!
    exec {fd}>&-
    run+=(VGS_TUI_LOGGED=1)
  fi
  # Under another recorder, whose terminal is recorded too, that one serves.
  if ! _vgs_tui_recorder; then
    _vgs_tui_recorder_file="$_vgs_tui_transcript.request"
    run+=(VGS_TUI_RECORDER="$BASHPID $_vgs_tui_recorder_file")
  fi
  _vgs_tui_cooked="$(stty -g </dev/tty 2>/dev/null)" || _vgs_tui_cooked=""
  run+=(VGS_TUI_TRANSCRIPT="$_vgs_tui_transcript" SHELL="$BASH" script -qef)
  [[ -z $clean_fd ]] || run+=(--log-out "/dev/fd/$clean_fd")
  run+=(--log-out "$_vgs_tui_transcript" -c "$cmd")
  vgs_tui_forwarded "${run[@]}"
  status=$vgs_tui_forwarded_status
  trap 'exit 129' HUP
  trap 'exit 143' TERM
  if [[ -n $clean_fd ]]; then
    exec {clean_fd}>&-
    wait "$clean_pid" || :
  fi
  if [[ -n $display_pid ]]; then
    exec 1>&"$display_fd" {display_fd}>&-
    wait "$display_pid" || status=1
  fi
  exit "$status"
}

# The OSC number of the marks around a command's output: one no terminal
# handles, so the terminal draws nothing for them and the log's cleaner
# drops them. The OSC tables of foot (osc.c osc_dispatch), kitty
# (vt-parser.c dispatch_osc) and Ghostty (terminal/osc.zig) discard unknown OSCs;
# kitty also logs it as an unknown escape code.
_vgs_tui_mark_osc=8913
# How long an end mark may take to reach the transcript after the command
# exits, in seconds: bound the wait if the transcript writer stalls.
_vgs_tui_mark_ceiling=10
vgs_tui_interval_from="" vgs_tui_interval_nonce="" vgs_tui_unread=""

# Notes the transcript's length and writes a start mark that names a fresh
# nonce, before the command whose output vgs_tui_interval_cut takes.
vgs_tui_interval_open() {
  vgs_tui_interval_from="$(stat -c %s -- "${VGS_TUI_TRANSCRIPT:-}" 2>/dev/null)" || vgs_tui_interval_from=""
  vgs_tui_interval_nonce="$BASHPID.$SRANDOM$SRANDOM"
  printf '\e]%s;vgs-step;%s;start\a' "$_vgs_tui_mark_osc" "$vgs_tui_interval_nonce"
}

# Writes the command's output, between the open mark and an end mark, from
# the transcript into FILE. The end mark is written here, after the command
# exited, so every byte the command wrote to the terminal precedes it on
# the one pty, and once the mark is in the transcript, so is all of that.
# GNU tail -f follows the file by inotify, so the wait is a read, not a
# poll. awk splits the stream at BEL, the byte that ends a mark, and sees
# the mark when its BEL arrives; grep matches only whole lines, and nothing
# follows the mark until the cut ends. Returns 1 with vgs_tui_unread set,
# absent when the transcript was not there, late when the end mark did not
# arrive within the ceiling, lost when a mark is not in what arrived,
# copy-failed when the copy failed.
vgs_tui_interval_cut() { # FILE
  local from="$vgs_tui_interval_from" transcript="${VGS_TUI_TRANSCRIPT:-}" start end at mark first="" last="" follow follower arrived=1
  vgs_tui_unread=copy-failed
  printf -v start '\e]%s;vgs-step;%s;start\a' "$_vgs_tui_mark_osc" "$vgs_tui_interval_nonce"
  printf -v end '\e]%s;vgs-step;%s;end\a' "$_vgs_tui_mark_osc" "$vgs_tui_interval_nonce"
  printf '%s' "$end"
  if [[ -z $from || ! -f $transcript ]]; then vgs_tui_unread=absent; return 1; fi
  exec {follow}< <(exec timeout "$_vgs_tui_mark_ceiling" tail -c "+$((from + 1))" -f -- "$transcript")
  follower=$!
  LC_ALL=C awk -v RS='\a' -v mark="${end%$'\a'}" 'index($0, mark) { seen = 1; exit } END { exit !seen }' <&"$follow" || arrived=0
  exec {follow}<&-
  kill "$follower" 2>/dev/null || :
  wait "$follower" 2>/dev/null || :
  if [[ $arrived == 0 ]]; then vgs_tui_unread=late; return 1; fi
  # grep -b prints each mark's byte offset from FROM.
  while IFS=: read -r at mark; do
    if [[ $mark == "$start" && -z $first ]]; then first="$at"
    elif [[ $mark == "$end" ]]; then last="$at"
    fi
  done < <(tail -c "+$((from + 1))" -- "$transcript" | LC_ALL=C grep -a -b -o -F -e "$start" -e "$end")
  if [[ -z $first || -z $last ]] || (( last < first )); then vgs_tui_unread=lost; return 1; fi
  head -c "$((from + last))" -- "$transcript" | tail -c "+$((from + first + ${#start} + 1))" >"$1"
}

# FILE's directory is made when absent. A FILE that cannot be opened is
# refused before COMMAND runs.
vgs_tui_logged() { # FILE COMMAND [ARG...]
  local file="${1:-}"
  [[ -n $file && $# -ge 2 ]] || _vgs_tui_refuse 2 "logged=missing" "VGS cannot start this task because its command or log file is missing. Close it and report the details above." || return
  shift
  { mkdir -p -- "$(dirname -- "$file")" && : >>"$file"; } 2>/dev/null ||
    _vgs_tui_refuse 1 "logged=$file reason=open-failed" "VGS cannot write the task log. Check access to $file, then try again." || return
  "$@" 2>>"$file"
}

vgs_tui_logged_text() { # FILE COMMAND [ARG...]
  local output
  output="$(vgs_tui_logged "$@")" || return
  vgs_tui_text "$output"
}

# A line ended by a newline that no carriage return came before is shown
# through _vgs_tui_print; a carriage-return segment, as a progress line
# redraws, and the newline that ends it pass as they are, since a wrap
# would break the redraw.
vgs_tui_split() { # FILE KEY COMMAND [ARG...]
  local file="${1:-}" key="${2:-}" fd status had_errexit="" segment="" char terminator redrawn="" width
  [[ -n $file && -n $key && $# -ge 3 ]] || _vgs_tui_refuse 2 "split=missing" "VGS cannot show this task's output because its request is incomplete. Close it and report the details above." || return
  shift 2
  { mkdir -p -- "$(dirname -- "$file")" && : >>"$file"; } 2>/dev/null ||
    _vgs_tui_refuse 1 "split=$file reason=open-failed" "VGS cannot write the task log. Check access to $file, then try again." || return
  exec {fd}>>"$file" || _vgs_tui_refuse 1 "split=$file reason=open-failed" "VGS cannot write the task log. Check access to $file, then try again." || return
  [[ $- == *e* ]] && had_errexit=1
  set +e
  width="$(_vgs_tui_width)"
  ( exec {fd}>&-; "$@" ) 2>&1 | {
    while LC_ALL=C IFS= read -r -N 1 char; do
      case "$char" in
        $'\n'|$'\r')
          terminator="$char"
          if [[ $terminator == $'\n' && $segment == "$key":\ * ]]; then
            printf '%s\n' "$segment" >&"$fd" || exit 1
          elif [[ $terminator == $'\r' || -n $redrawn ]]; then
            printf '%s%s' "$segment" "$terminator" || exit 1
          else
            _vgs_tui_print "" "$segment" "$width" output || exit 1
          fi
          [[ $terminator == $'\n' ]] && redrawn="" || redrawn=1
          segment=""
          ;;
        *) segment+="$char" ;;
      esac
    done
    if [[ -n $segment ]]; then
      case "$segment" in
        "$key":\ *) printf '%s\n' "$segment" >&"$fd" || exit 1 ;;
        *) printf '%s' "$segment" || exit 1 ;;
      esac
    fi
  }
  status=${PIPESTATUS[0]}
  [[ -z $had_errexit ]] || set -e
  exec {fd}>&-
  return "$status"
}

_vgs_tui_keyed() { printf '%s\n' "$1" >&2; }
vgs_tui_note() { vgs_tui_logged "$1" _vgs_tui_keyed "$2"; } # FILE LINE

vgs_tui_failed() { # FILE LINE...
  local file="$1" text
  shift
  printf -v text '%s\n\n' "$@" "The details are in ${file/#"$HOME"/\~}."
  _vgs_tui_gap >&2
  vgs_tui_error "${text%$'\n\n'}"
}

vgs_tui_refuse() { # FILE STATUS KEY_LINE SENTENCE...
  local file="$1" refused="$2"
  vgs_tui_note "$file" "$3" || :
  shift 3
  vgs_tui_failed "$file" "$@"
  return "$refused"
}

# stty prints 0 columns for a terminal nobody gave a size, such as a
# pseudo-terminal a test opens. Without a terminal the open of /dev/tty
# fails, and bash reports a redirection it cannot make on the stderr in
# force then, so stderr is silenced first.
vgs_tui_columns() {
  local size
  size="$(stty size 2>/dev/null </dev/tty)" || size=""
  size="${size##* }"
  [[ $size =~ ^[123456789][0123456789]*$ ]] || size=80
  printf '%s\n' "$size"
}

# The presenter's closing prompt, which a `plain` script that fails calls
# itself, since the presenter shows it only under the full presentation. It
# goes to /dev/tty, so a redirected caller still shows it. Replies to
# queries the command sent the terminal are still queued on the tty and
# would answer the keypress for the user, so they are dropped first. With
# MARKER, a file the caller made, the prompt also ends once the file is
# gone: the key is read with a 0.2 s timeout and the file looked for
# between reads, so a later run can close a window that waits here.
# 69, sysexits' EX_UNAVAILABLE, is a refusal before anything ran, whose
# sentence already says what the user needs: nothing failed, so the prompt
# names no outcome. OUTCOME, the kind of the package outcome the presenter
# judged, names a failure of the package's own tests instead of a generic
# one.
vgs_tui_close_prompt() { # CODE [MARKER] [OUTCOME]
  local code="$1" marker="${2:-}" outcome="${3:-}" status words
  [[ $code != 130 ]] || return 0
  _vgs_tui_has_terminal || return 0
  _vgs_tui_drain_terminal
  _vgs_tui_gap >/dev/tty
  if [[ $code == 0 ]]; then
    printf '%*s%s● \033[0mDone. Press any key to close.' "$_vgs_tui_edge" '' "$(vgs_tui_sgr "${VGS_TUI_SUCCESS:-}" 32)" >/dev/tty
  elif [[ $code == 69 ]]; then
    printf '%*s%s● \033[0mPress any key to close.' "$_vgs_tui_edge" '' "$(vgs_tui_sgr "${VGS_TUI_ACCENT:-}" 36)" >/dev/tty
  else
    words='The task failed.'
    [[ $outcome != package-check-failed ]] || words='Package tests failed.'
    printf '%*s%s● \033[0m%s Press any key to close.' "$_vgs_tui_edge" '' "$(vgs_tui_sgr "${VGS_TUI_DANGER:-}" 31)" "$words" >/dev/tty
  fi
  if [[ -n $marker ]]; then
    while [[ -e $marker ]]; do
      status=0
      read -rsn 1 -t 0.2 _ </dev/tty || status=$?
      # Above 128 is the timeout; any other end is a key, or a terminal
      # that can no longer be read.
      [[ $status -gt 128 ]] || break
    done
  else
    read -rsn 1 _ </dev/tty || :
  fi
  printf '\n' >/dev/tty
}

_vgs_tui_drain_terminal() {
  while read -rsn 1 -t 0.1 _ </dev/tty; do :; done
}
